import AppKit

/// Makes a small Mac app for a Windows program, so it opens from Launchpad, the Dock or Spotlight
/// with one click. The app is a launcher script that starts the program with Wine in its bottle.
enum MacShortcut {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Winery", isDirectory: true)
    }

    private static let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    /// Creates (or replaces) the app and returns its location.
    @discardableResult
    static func create(name: String, exe: URL, bottle: Bottle, wine: WineEnvironment) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        var app = folder.appendingPathComponent("\(safe).app", isDirectory: true)
        // Another bottle already has a program with this name: keep both.
        if fm.fileExists(atPath: app.path), launcherTarget(app)?.prefix != bottle.url.path {
            app = folder.appendingPathComponent("\(safe) (\(bottle.config.name)).app", isDirectory: true)
        }
        try? fm.removeItem(at: app)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        do {
            try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
            try fm.createDirectory(at: resources, withIntermediateDirectories: true)

            let slug = (bottle.id + "." + safe).lowercased().filter { $0.isLetter || $0.isNumber || $0 == "." }
            let info: [String: Any] = [
                "CFBundleExecutable": "launcher",
                "CFBundleIdentifier": "local.winery.program.\(slug)",
                "CFBundleName": name,
                "CFBundleDisplayName": name,
                "CFBundlePackageType": "APPL",
                "CFBundleShortVersionString": "1.0",
                "CFBundleVersion": "1",
                "CFBundleIconFile": "AppIcon",
                "LSMinimumSystemVersion": "14.0",
                "NSHighResolutionCapable": true,
                "WineryBottle": bottle.url.path,
                "WineryProgram": exe.path,
            ]
            let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try plist.write(to: contents.appendingPathComponent("Info.plist"))

            let launcher = macOS.appendingPathComponent("launcher")
            try script(name: name, exe: exe, bottle: bottle, wine: wine).write(to: launcher, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
        } catch {
            try? fm.removeItem(at: app)
            return nil
        }
        writeIcon(for: exe, to: resources.appendingPathComponent("AppIcon.icns"))
        run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        run(lsregister, ["-f", app.path])
        return app
    }

    static func remove(_ path: String?) {
        guard let path, path.hasPrefix(folder.path + "/") else { return }
        run(lsregister, ["-u", path])
        try? FileManager.default.removeItem(atPath: path)
    }

    private static func launcherTarget(_ app: URL) -> (prefix: String, exe: String)? {
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let prefix = info["WineryBottle"] as? String, let exe = info["WineryProgram"] as? String else { return nil }
        return (prefix, exe)
    }

    private static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    private static func script(name: String, exe: URL, bottle: Bottle, wine: WineEnvironment) -> String {
        let missingWine = String(localized: "Wine is not installed. Open Winery to set it up.")
        let missingFile = String(localized: "“\(name)” is no longer in its bottle. Open Winery to add it again.")
        return """
        #!/bin/sh
        # Made by Winery: opens \(name) with Wine in the bottle “\(bottle.config.name)”.
        WINE=\(quote(wine.wine.path))
        EXE=\(quote(exe.path))
        export WINEPREFIX=\(quote(bottle.url.path))
        export WINEDEBUG=-all MVK_CONFIG_LOG_LEVEL=0 WINEDLLOVERRIDES='winemenubuilder.exe=d'
        export PATH=\(quote(wine.bin.path)):/usr/bin:/bin:/usr/sbin:/sbin
        alert() { /usr/bin/osascript -e "display alert \\"$1\\" as critical" >/dev/null 2>&1; exit 1; }
        [ -x "$WINE" ] || alert \(quote(missingWine))
        [ -f "$EXE" ] || alert \(quote(missingFile))
        cd "$(dirname "$EXE")" || exit 1
        exec "$WINE" "$EXE" "$@"

        """
    }

    private static func writeIcon(for exe: URL, to icns: URL) {
        let fm = FileManager.default
        let set = fm.temporaryDirectory.appendingPathComponent("winery-\(UUID().uuidString).iconset", isDirectory: true)
        defer { try? fm.removeItem(at: set) }
        guard (try? fm.createDirectory(at: set, withIntermediateDirectories: true)) != nil else { return }
        for side in [16, 32, 128, 256, 512] {
            guard let one = ProgramIcon.png(for: exe, side: side), let two = ProgramIcon.png(for: exe, side: side * 2) else {
                // No icon in the program: use Winery's own.
                if let own = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") { try? fm.copyItem(at: own, to: icns) }
                return
            }
            try? one.write(to: set.appendingPathComponent("icon_\(side)x\(side).png"))
            try? two.write(to: set.appendingPathComponent("icon_\(side)x\(side)@2x.png"))
        }
        run("/usr/bin/iconutil", ["-c", "icns", set.path, "-o", icns.path])
    }

    private static func run(_ tool: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }
}
