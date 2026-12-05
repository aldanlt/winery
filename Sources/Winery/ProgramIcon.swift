import AppKit

/// Reads the icon embedded in a Windows executable (its largest RT_GROUP_ICON image).
enum ProgramIcon {
    private static var cache: [String: NSImage] = [:]
    private static let lock = NSLock()

    /// The program's icon, or nil if it has none. Cached per file.
    static func image(for exe: URL) -> NSImage? {
        let key = exe.path
        lock.lock(); let hit = cache[key]; lock.unlock()
        if let hit { return hit }
        guard let data = icoData(for: exe), let image = NSImage(data: data) else { return nil }
        lock.lock(); cache[key] = image; lock.unlock()
        return image
    }

    /// The best icon as a one-image .ico file.
    static func icoData(for exe: URL) -> Data? {
        guard let data = try? Data(contentsOf: exe, options: .mappedIfSafe), data.count > 0x40 else { return nil }
        func u16(_ o: Int) -> Int? { o >= 0 && o + 2 <= data.count ? Int(data[o]) | Int(data[o + 1]) << 8 : nil }
        func u32(_ o: Int) -> Int? {
            guard o >= 0, o + 4 <= data.count else { return nil }
            return Int(data[o]) | Int(data[o + 1]) << 8 | Int(data[o + 2]) << 16 | Int(data[o + 3]) << 24
        }
        guard u16(0) == 0x5A4D, let pe = u32(0x3C), u32(pe) == 0x0000_4550,
              let sections = u16(pe + 6), let optSize = u16(pe + 20), let magic = u16(pe + 24) else { return nil }
        let opt = pe + 24
        let is64 = magic == 0x20B
        let dirCount = u32(opt + (is64 ? 108 : 92)) ?? 0
        let dirs = opt + (is64 ? 112 : 96)
        guard dirCount > 2, let rsrcRVA = u32(dirs + 16), rsrcRVA != 0 else { return nil }
        let sectionTable = opt + optSize
        func offset(_ rva: Int) -> Int? {
            for i in 0..<min(sections, 96) {
                let s = sectionTable + i * 40
                guard let vsize = u32(s + 8), let va = u32(s + 12), let rawSize = u32(s + 16), let raw = u32(s + 20) else { return nil }
                if rva >= va && rva < va + max(vsize, rawSize) { return rva - va + raw }
            }
            return nil
        }
        guard let root = offset(rsrcRVA) else { return nil }

        /// Entries of a resource directory: (id or nil for named, offset field).
        func entries(_ dir: Int) -> [(id: Int?, target: Int)] {
            guard let named = u16(dir + 12), let ids = u16(dir + 14) else { return [] }
            var result: [(Int?, Int)] = []
            for i in 0..<min(named + ids, 4096) {
                let e = dir + 16 + i * 8
                guard let name = u32(e), let target = u32(e + 4) else { break }
                result.append((name & 0x8000_0000 != 0 ? nil : name, target))
            }
            return result
        }
        /// Follows subdirectories down to the first data entry and returns its bytes.
        func leaf(_ target: Int) -> Data? {
            var t = target
            for _ in 0..<4 {
                if t & 0x8000_0000 != 0 {
                    guard let first = entries(root + (t & 0x7FFF_FFFF)).first else { return nil }
                    t = first.target
                } else {
                    guard let rva = u32(root + t), let size = u32(root + t + 4), let o = offset(rva),
                          size > 0, o + size <= data.count else { return nil }
                    return data.subdata(in: o..<o + size)
                }
            }
            return nil
        }
        let types = entries(root)
        guard let groupType = types.first(where: { $0.id == 14 }), groupType.target & 0x8000_0000 != 0,
              let iconType = types.first(where: { $0.id == 3 }), iconType.target & 0x8000_0000 != 0,
              let groupEntry = entries(root + (groupType.target & 0x7FFF_FFFF)).first,
              let group = leaf(groupEntry.target), group.count >= 6 else { return nil }
        let icons = entries(root + (iconType.target & 0x7FFF_FFFF))

        // GRPICONDIR: 6-byte header, then 14-byte entries ending in the RT_ICON id.
        let count = Int(group[group.startIndex + 4]) | Int(group[group.startIndex + 5]) << 8
        var best: (size: Int, bits: Int, header: Data, id: Int)?
        for i in 0..<count {
            let e = group.startIndex + 6 + i * 14
            guard e + 14 <= group.endIndex else { break }
            let w = Int(group[e]) == 0 ? 256 : Int(group[e])
            let bits = Int(group[e + 6]) | Int(group[e + 7]) << 8
            let id = Int(group[e + 12]) | Int(group[e + 13]) << 8
            if best == nil || (w, bits) > (best!.size, best!.bits) {
                best = (w, bits, group.subdata(in: e..<e + 12), id)
            }
        }
        guard let best, let iconEntry = icons.first(where: { $0.id == best.id }),
              let image = leaf(iconEntry.target) else { return nil }

        // ICONDIR + one ICONDIRENTRY (the group entry with a file offset instead of the id) + image.
        var ico = Data([0, 0, 1, 0, 1, 0])
        ico.append(best.header.prefix(8))
        var size = UInt32(image.count).littleEndian
        ico.append(Data(bytes: &size, count: 4))
        var start = UInt32(22).littleEndian
        ico.append(Data(bytes: &start, count: 4))
        ico.append(image)
        return ico
    }

    /// The icon drawn on a canvas of `side` points: crisp when it is large, scaled up smoothly when not.
    static func png(for exe: URL, side: Int) -> Data? {
        guard let image = image(for: exe) else { return nil }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)
        guard let rep else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        let inset = CGFloat(side) * 0.1
        image.draw(in: NSRect(x: inset, y: inset, width: CGFloat(side) - 2 * inset, height: CGFloat(side) - 2 * inset))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
