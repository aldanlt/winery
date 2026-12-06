import AppKit

/// Makes a small Mac app for a Windows program, so it opens from Launchpad, the Dock or Spotlight
/// with one click. The app is a launcher script that starts the program with Wine in its bottle.
enum MacShortcut {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Winery", isDirectory: true)
    }

    /// Bumped whenever the launcher changes, so apps made by older versions are rebuilt.
    static let version = 3

    private static let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    /// Creates the app, or rebuilds the one at `replacing`, and returns its location.
    /// Never overwrites the app of another program: names get " (Bottle)" or a number instead.
    @discardableResult
    static func create(name: String, exe: URL, bottle: Bottle, wine: WineEnvironment, replacing: String? = nil) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
        let app = availablePath(for: safe.isEmpty ? "Program" : safe, exe: exe, bottle: bottle, replacing: replacing)
        try? fm.removeItem(at: app)
        if let replacing, replacing != app.path { remove(replacing) }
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
                "WineryShortcutVersion": version,
            ]
            let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try plist.write(to: contents.appendingPathComponent("Info.plist"))

            PointerFix.install(into: bottle.url)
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

    /// The first free name: "Name.app", then "Name (Bottle).app", then "Name (Bottle) 2.app"…
    /// A slot is free if nothing is there, or it is this same program's app.
    private static func availablePath(for safe: String, exe: URL, bottle: Bottle, replacing: String?) -> URL {
        let fm = FileManager.default
        let bottleName = bottle.config.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        var names = [safe, "\(safe) (\(bottleName))"]
        names += (2...99).map { "\(safe) (\(bottleName)) \($0)" }
        for n in names {
            let url = folder.appendingPathComponent("\(n).app", isDirectory: true)
            if !fm.fileExists(atPath: url.path) || url.path == replacing { return url }
            if let t = launcherTarget(url), t.prefix == bottle.url.path, t.exe == exe.path { return url }
        }
        return folder.appendingPathComponent("\(safe) \(UUID().uuidString.prefix(4)).app", isDirectory: true)
    }

    /// True for an app made by an older Winery (its launcher needs rebuilding).
    static func isOutdated(_ path: String) -> Bool {
        guard let info = NSDictionary(contentsOf: URL(fileURLWithPath: path).appendingPathComponent("Contents/Info.plist"))
        else { return false }
        return (info["WineryShortcutVersion"] as? Int ?? 1) < version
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
        // Through winerylaunch.exe when the bottle has it, so pointer-input programs (Unity 6) get clicks.
        var viaLauncher = ""
        if let l = PointerFix.launcher(for: exe, in: bottle.url) {
            viaLauncher = "[ -f \(quote(l.file.path)) ] && exec \"$WINE\" \(quote(l.windows)) \(quote(PointerFix.windowsPath(exe))) \"$@\"\n"
        }
        return """
        #!/bin/sh
        # Made by Winery: opens \(name) with Wine in the bottle “\(bottle.config.name)”.
        WINE=\(quote(wine.wine.path))
        EXE=\(quote(exe.path))
        export WINEPREFIX=\(quote(bottle.url.path))
        export WINEDEBUG=-all MVK_CONFIG_LOG_LEVEL=0 WINEDLLOVERRIDES='winemenubuilder.exe=d'
        export DXVK_ASYNC=1 DXVK_LOG_LEVEL=none
        export PATH=\(quote(wine.bin.path)):/usr/bin:/bin:/usr/sbin:/sbin
        alert() { /usr/bin/osascript -e "display alert \\"$1\\" as critical" >/dev/null 2>&1; exit 1; }
        [ -x "$WINE" ] || alert \(quote(missingWine))
        [ -f "$EXE" ] || alert \(quote(missingFile))
        cd "$(dirname "$EXE")" || exit 1
        \(viaLauncher)exec "$WINE" "$EXE" "$@"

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
