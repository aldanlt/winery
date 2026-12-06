import Foundation

/// Mouse clicks for programs that read the mouse as a "pointer" (Unity 6 games and others).
///
/// They call EnableMouseInPointer and then only look at WM_POINTER* messages, which Wine never
/// sends for the mouse (Wine bug 53847): the cursor moves but no click registers. Winery starts
/// .exe programs through winerylaunch.exe, which loads winerypointer.dll into them; the DLL turns
/// mouse messages into pointer messages, as Windows does. Programs that do not ask for pointer
/// input see no change. Both are built from Native/ and ship inside Winery (Resources/native).
enum PointerFix {
    static let files = ["winerylaunch.exe", "winerypointer.dll"]

    /// Resources/native/{x64,x32} inside the app.
    static var bundled: URL? {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("native", isDirectory: true),
              FileManager.default.fileExists(atPath: dir.appendingPathComponent("x64/winerylaunch.exe").path) else { return nil }
        return dir
    }

    /// Bottle folders: 64-bit files go to system32, 32-bit ones to syswow64 (or system32 in a 32-bit bottle).
    private static func targets(_ bottle: URL) -> [(arch: String, dir: URL, windows: String)] {
        let windows = bottle.appendingPathComponent("drive_c/windows", isDirectory: true)
        if FileManager.default.fileExists(atPath: windows.appendingPathComponent("syswow64").path) {
            return [("x64", windows.appendingPathComponent("system32"), "C:\\windows\\system32"),
                    ("x32", windows.appendingPathComponent("syswow64"), "C:\\windows\\syswow64")]
        }
        return [("x32", windows.appendingPathComponent("system32"), "C:\\windows\\system32")]
    }

    /// Copies the launcher and the DLL into the bottle when they are missing or different. Cheap when up to date.
    @discardableResult
    static func install(into bottle: URL) -> Bool {
        guard let source = bundled else { return false }
        let fm = FileManager.default
        var ok = true
        for t in targets(bottle) where fm.fileExists(atPath: t.dir.path) {
            for file in files {
                let from = source.appendingPathComponent("\(t.arch)/\(file)")
                let to = t.dir.appendingPathComponent(file)
                if fm.contentsEqual(atPath: from.path, andPath: to.path) { continue }
                try? fm.removeItem(at: to)
                if (try? fm.copyItem(at: from, to: to)) == nil { ok = false }
            }
        }
        return ok
    }

    /// The launcher that matches a program (its Mac file and its Windows path), if the bottle has it.
    static func launcher(for exe: URL, in bottle: URL) -> (file: URL, windows: String)? {
        guard ["exe", "com"].contains(exe.pathExtension.lowercased()) else { return nil }
        let want = isPE64(exe) ? "x64" : "x32"
        guard let match = targets(bottle).first(where: { $0.arch == want }) else { return nil }
        let file = match.dir.appendingPathComponent(files[0])
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return (file, match.windows + "\\" + files[0])
    }

    /// Wine arguments that start `exe` through the launcher, or nil to start it directly.
    static func arguments(for exe: URL, extra: [String] = [], in bottle: URL) -> [String]? {
        guard let launcher = launcher(for: exe, in: bottle) else { return nil }
        return [launcher.windows, windowsPath(exe)] + extra
    }

    /// A Mac path as Wine sees it on drive Z: (the whole Mac disk).
    static func windowsPath(_ url: URL) -> String {
        "Z:" + url.path.replacingOccurrences(of: "/", with: "\\")
    }

    /// True for a 64-bit (x86-64 or ARM64) Windows program, from its PE header.
    static func isPE64(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return true }
        defer { try? handle.close() }
        guard let dos = try? handle.read(upToCount: 64), dos.count == 64, dos[0] == 0x4D, dos[1] == 0x5A else { return true }
        let peOffset = UInt64(dos[60]) | UInt64(dos[61]) << 8 | UInt64(dos[62]) << 16 | UInt64(dos[63]) << 24
        guard (try? handle.seek(toOffset: peOffset)) != nil,
              let pe = try? handle.read(upToCount: 6), pe.count == 6, pe[0] == 0x50, pe[1] == 0x45 else { return true }
        let machine = UInt16(pe[4]) | UInt16(pe[5]) << 8
        return machine != 0x014C // IMAGE_FILE_MACHINE_I386
    }
}
