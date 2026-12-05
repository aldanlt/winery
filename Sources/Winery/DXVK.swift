import Foundation

/// DirectX 10/11 through Vulkan (DXVK-macOS) and MoltenVK, instead of Wine's OpenGL-based Direct3D,
/// which cannot create DirectX 11 devices on macOS. The DLLs ship inside Winery (zlib licence).
enum DXVK {
    static let dlls = ["d3d11", "d3d10core"]

    /// Resources/dxvk/{x64,x32} inside the app.
    static var bundled: URL? {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("dxvk", isDirectory: true),
              FileManager.default.fileExists(atPath: dir.appendingPathComponent("x64/d3d11.dll").path) else { return nil }
        return dir
    }

    static var isAvailable: Bool { bundled != nil }

    /// Folders of a bottle: 64-bit DLLs go to system32, 32-bit ones to syswow64 (or system32 in a 32-bit bottle).
    private static func targets(_ bottle: URL) -> [(arch: String, wineArch: String, dir: URL)] {
        let windows = bottle.appendingPathComponent("drive_c/windows", isDirectory: true)
        let wow64 = windows.appendingPathComponent("syswow64", isDirectory: true)
        if FileManager.default.fileExists(atPath: wow64.path) {
            return [("x64", "x86_64-windows", windows.appendingPathComponent("system32")), ("x32", "i386-windows", wow64)]
        }
        return [("x32", "i386-windows", windows.appendingPathComponent("system32"))]
    }

    /// Copies DXVK's DLLs into the bottle. The overrides that make Wine use them are set separately.
    static func copy(into bottle: URL) -> Bool {
        guard let source = bundled else { return false }
        let fm = FileManager.default
        for t in targets(bottle) {
            for dll in dlls {
                let from = source.appendingPathComponent("\(t.arch)/\(dll).dll")
                let to = t.dir.appendingPathComponent("\(dll).dll")
                try? fm.removeItem(at: to)
                guard (try? fm.copyItem(at: from, to: to)) != nil else { return false }
            }
        }
        return true
    }

    /// Puts Wine's own DLLs back.
    static func restore(in bottle: URL, wine: WineEnvironment) {
        let fm = FileManager.default
        let lib = wine.bin.deletingLastPathComponent().appendingPathComponent("lib/wine", isDirectory: true)
        for t in targets(bottle) {
            for dll in dlls {
                let to = t.dir.appendingPathComponent("\(dll).dll")
                let from = lib.appendingPathComponent("\(t.wineArch)/\(dll).dll")
                guard fm.fileExists(atPath: from.path) else { continue }
                try? fm.removeItem(at: to)
                try? fm.copyItem(at: from, to: to)
            }
        }
    }

    /// True when the bottle's d3d11.dll is DXVK's (it embeds its name; Wine's does not).
    static func isInstalled(in bottle: URL) -> Bool {
        guard let t = targets(bottle).first,
              let data = try? Data(contentsOf: t.dir.appendingPathComponent("d3d11.dll"), options: .mappedIfSafe)
        else { return false }
        return data.range(of: Data("DXVK".utf8)) != nil
    }
}
