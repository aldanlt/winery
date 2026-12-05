import AppKit
import Foundation

@MainActor
final class BottleStore: ObservableObject {
    static let shared = BottleStore()

    @Published var bottles: [Bottle] = []
    @Published var log = ""
    /// Bottle id → what it is doing right now (shown as progress).
    @Published var busy: [String: String] = [:]
    /// Files opened from Finder, waiting for the user to pick a bottle.
    @Published var pendingOpen: [URL] = []
    /// Folder shown in the "Add Folder" sheet.
    @Published var folderRequest: FolderRequest?
    @Published var wine: WineEnvironment? = WineEnvironment.detect()
    @Published var verbose = UserDefaults.standard.bool(forKey: "verbose") {
        didSet { UserDefaults.standard.set(verbose, forKey: "verbose") }
    }

    let root: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Winery/Bottles", isDirectory: true)

    /// Running Winetricks process per bottle, so it can be stopped.
    private var running: [String: Process] = [:]
    private var cancelled: Set<String> = []

    init() {
        Self.migrateFromBarrica()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        reload()
    }

    /// The app used to be called Barrica: move its bottles over the first time Winery runs.
    private static func migrateFromBarrica() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let old = support.appendingPathComponent("Barrica", isDirectory: true)
        let new = support.appendingPathComponent("Winery", isDirectory: true)
        if fm.fileExists(atPath: old.path) && !fm.fileExists(atPath: new.path) {
            try? fm.moveItem(at: old, to: new)
        }
    }

    func canCancel(_ b: Bottle) -> Bool { running[b.id] != nil }

    /// Stops the install running in a bottle and everything Wine started for it.
    func cancelInstall(_ b: Bottle) {
        guard let process = running[b.id] else { return }
        cancelled.insert(b.id)
        process.terminate()
        if let wine {
            let environment = env(b)
            Task { await Shell.run(wine.wineserver, ["-k"], environment: environment, onOutput: { _ in }) }
        }
        fail(b, String(localized: "Install stopped."))
    }

    func bottle(_ id: String) -> Bottle? { bottles.first { $0.id == id } }

    func reload() {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        bottles = dirs.compactMap(Bottle.load).sorted { $0.config.created < $1.config.created }
    }

    func redetectWine() { wine = WineEnvironment.detect() }

    /// Files and folders opened from Finder or dropped on the Dock icon.
    /// With a single bottle there is nothing to ask: use it directly.
    func handleOpened(_ urls: [URL]) {
        guard bottles.count == 1, let b = bottles.first else {
            pendingOpen.append(contentsOf: urls)
            return
        }
        route(urls, to: b)
    }

    func route(_ urls: [URL], to b: Bottle) {
        for url in urls where !url.hasDirectoryPath { open(url, in: b) }
        if let folder = urls.first(where: \.hasDirectoryPath) {
            folderRequest = FolderRequest(bottleID: b.id, url: folder)
        }
    }

    // MARK: - Log

    func appendLog(_ text: String) {
        log += text
        if log.count > 300_000 { log = String(log.suffix(200_000)) }
    }

    func logLine(_ line: String) {
        if !log.isEmpty && !log.hasSuffix("\n") { log += "\n" }
        appendLog(line + "\n")
    }

    private func start(_ b: Bottle, _ message: String) { logLine("▶︎ [\(b.config.name)] \(message)") }
    private func done(_ b: Bottle, _ message: String) { logLine("■ [\(b.config.name)] \(message)") }
    private func fail(_ b: Bottle, _ message: String) { logLine("✖︎ [\(b.config.name)] \(message)") }

    private func env(_ b: Bottle, extraOverrides: String? = nil) -> [String: String] {
        wine?.environment(prefix: b.url, verbose: verbose, extraOverrides: extraOverrides) ?? [:]
    }

    // MARK: - Bottles

    /// Creates the folder right away (so it shows in the list) and sets up Wine in the background.
    @discardableResult
    func create(name: String, version: WindowsVersion) -> Bottle {
        let slug = name.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(24)
        let dir = root.appendingPathComponent("\(slug.isEmpty ? "bottle" : String(slug))-\(UUID().uuidString.prefix(6))",
                                              isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let bottle = Bottle(url: dir, config: BottleConfig(name: name, windowsVersion: version))
        bottle.save()
        bottles.append(bottle)
        Task { await initialize(bottle) }
        return bottle
    }

    func initialize(_ b: Bottle) async {
        guard let wine else { return }
        busy[b.id] = String(localized: "Creating the bottle…")
        start(b, String(localized: "Creating bottle (\(b.config.windowsVersion.label))…"))
        // Empty mscoree/mshtml: skip the Mono and Gecko install dialogs during setup.
        let code = await Shell.run(wine.wine, ["wineboot", "--init"],
                                   environment: env(b, extraOverrides: "mscoree,mshtml="), onOutput: appendLog)
        await Shell.run(wine.wine, ["winecfg", "-v", b.config.windowsVersion.rawValue],
                        environment: env(b), onOutput: appendLog)
        await Shell.run(wine.wineserver, ["-w"], environment: env(b), onOutput: appendLog)
        busy[b.id] = nil
        if code == 0 && b.isInitialized {
            done(b, String(localized: "Bottle ready."))
        } else {
            fail(b, String(localized: "The bottle was not set up correctly (code \(Int(code)))."))
        }
        objectWillChange.send()
    }

    func delete(_ b: Bottle) async {
        if let wine {
            await Shell.run(wine.wineserver, ["-k"], environment: env(b), onOutput: { _ in })
        }
        do {
            try FileManager.default.trashItem(at: b.url, resultingItemURL: nil)
            done(b, String(localized: "Bottle moved to the Trash."))
        } catch {
            fail(b, String(localized: "Could not delete it: \(error.localizedDescription)"))
        }
        reload()
    }

    func update(_ b: Bottle) {
        b.save()
        if let i = bottles.firstIndex(where: { $0.id == b.id }) { bottles[i] = b }
    }

    func rename(_ b: Bottle, to name: String) {
        var copy = bottle(b.id) ?? b
        copy.config.name = name
        update(copy)
    }

    func setWindowsVersion(_ b: Bottle, _ version: WindowsVersion) async {
        guard let wine else { return }
        var copy = bottle(b.id) ?? b
        copy.config.windowsVersion = version
        update(copy)
        busy[b.id] = String(localized: "Switching to \(version.label)…")
        await Shell.run(wine.wine, ["winecfg", "-v", version.rawValue], environment: env(b), onOutput: appendLog)
        busy[b.id] = nil
        done(b, String(localized: "Windows version: \(version.label)."))
    }

    // MARK: - Programs

    /// Opens a Windows file in the bottle according to its type.
    func open(_ file: URL, in b: Bottle) {
        let args: [String]
        switch file.pathExtension.lowercased() {
        case "msi": args = ["msiexec", "/i", file.path]
        case "bat", "cmd": args = ["cmd", "/c", file.path]
        case "exe", "com": args = [file.path]
        default: args = ["start", "/unix", file.path]
        }
        launch(args, in: b, directory: file.deletingLastPathComponent(), title: file.lastPathComponent)
    }

    /// Launches something in the bottle without blocking the UI.
    func launch(_ args: [String], in b: Bottle, directory: URL? = nil, title: String) {
        guard let wine else { return }
        start(b, title)
        let environment = env(b)
        Task {
            let code = await Shell.run(wine.wine, args, environment: environment, directory: directory,
                                       onOutput: appendLog)
            done(b, String(localized: "\(title) closed (code \(Int(code)))."))
        }
    }

    func killAll(_ b: Bottle) {
        guard let wine else { return }
        let environment = env(b)
        Task {
            await Shell.run(wine.wineserver, ["-k"], environment: environment, onOutput: appendLog)
            done(b, String(localized: "Closed every program in the bottle."))
        }
    }

    func pin(_ file: URL, in b: Bottle, name: String? = nil) {
        var copy = bottle(b.id) ?? b
        guard !copy.config.pinned.contains(where: { $0.path == file.path }) else { return }
        copy.config.pinned.append(PinnedProgram(name: name ?? file.deletingPathExtension().lastPathComponent, path: file.path))
        update(copy)
    }

    func unpin(_ p: PinnedProgram, in b: Bottle) {
        var copy = bottle(b.id) ?? b
        copy.config.pinned.removeAll { $0.id == p.id }
        update(copy)
    }

    // MARK: - Add folder

    /// Gets a program folder ready: optionally copies it into the bottle,
    /// installs its requirements with Winetricks and pins the main executable.
    func prepareFolder(_ folder: URL, main: URL?, verbs: [String], copyIntoBottle: Bool, in b: Bottle) async {
        let title = folder.lastPathComponent
        start(b, String(localized: "Preparing “\(title)”…"))
        var main = main

        if copyIntoBottle {
            busy[b.id] = String(localized: "Copying “\(title)”…")
            let games = b.driveC.appendingPathComponent("Games", isDirectory: true)
            var dest = games.appendingPathComponent(title, isDirectory: true)
            var n = 2
            while FileManager.default.fileExists(atPath: dest.path) {
                dest = games.appendingPathComponent("\(title) \(n)", isDirectory: true)
                n += 1
            }
            let target = dest
            do {
                try await Task.detached {
                    try FileManager.default.createDirectory(at: games, withIntermediateDirectories: true)
                    try FileManager.default.copyItem(at: folder, to: target)
                }.value
            } catch {
                busy[b.id] = nil
                fail(b, String(localized: "Could not copy “\(title)”: \(error.localizedDescription)"))
                return
            }
            if let m = main {
                let base = folder.standardizedFileURL.path
                main = target.appendingPathComponent(String(m.standardizedFileURL.path.dropFirst(base.count + 1)))
            }
            done(b, String(localized: "Copied to C:\\Games\\\(target.lastPathComponent)"))
        }

        cancelled.remove(b.id)
        var failed: [String] = []
        for (i, verb) in verbs.enumerated() {
            if cancelled.contains(b.id) { break }
            busy[b.id] = String(localized: "Installing \(verb) (\(i + 1) of \(verbs.count))…")
            if !(await install(verb, in: b, keepBusy: true)) { failed.append(verb) }
        }
        busy[b.id] = nil
        if cancelled.contains(b.id) {
            cancelled.remove(b.id)
            return
        }

        if let main {
            pin(main, in: b, name: title)
            done(b, String(localized: "“\(title)” is ready in Programs → Pinned (\(main.lastPathComponent))."))
        } else {
            done(b, String(localized: "No main file was chosen: open it with “Open File…”."))
        }
        if !failed.isEmpty {
            fail(b, String(localized: "Could not install: \(failed.joined(separator: ", ")). Check the log."))
        }
    }

    /// Start Menu shortcuts (.lnk) that installers leave in the bottle.
    func startMenuShortcuts(_ b: Bottle) -> [URL] {
        let fm = FileManager.default
        var roots = [b.driveC.appendingPathComponent("ProgramData/Microsoft/Windows/Start Menu/Programs")]
        let users = b.driveC.appendingPathComponent("users")
        for user in (try? fm.contentsOfDirectory(at: users, includingPropertiesForKeys: nil)) ?? [] {
            roots.append(user.appendingPathComponent("AppData/Roaming/Microsoft/Windows/Start Menu/Programs"))
        }
        var found: [URL] = []
        for root in roots {
            guard let e = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in e where url.pathExtension.lowercased() == "lnk" {
                let name = url.lastPathComponent.lowercased()
                if name.contains("uninstall") || name.contains("desinstalar") { continue }
                found.append(url)
            }
        }
        return found.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    // MARK: - Requirements (Winetricks)

    func installedComponents(_ b: Bottle) async -> Set<String> {
        guard let wine, let tricks = wine.winetricks, b.isInitialized else { return [] }
        let buffer = OutputBuffer()
        await Shell.run(tricks, ["list-installed"], environment: env(b), onOutput: buffer.append)
        let verbs = buffer.text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.range(of: #"^[a-z0-9][a-z0-9_\-]*$"#, options: .regularExpression) != nil }
        return Set(verbs)
    }

    @discardableResult
    func install(_ verb: String, in b: Bottle, keepBusy: Bool = false) async -> Bool {
        guard let wine, let tricks = wine.winetricks else { return false }
        if !keepBusy { busy[b.id] = String(localized: "Installing \(verb)…") }
        start(b, "winetricks \(verb)")
        // The .NET installers precompile their libraries with ngen.exe / mscorsvw.exe, which spin
        // forever under Wine. Precompiling is only an optimisation, so stop those processes as they appear.
        let usesDotNet = verb.hasPrefix("dotnet") || verb.hasPrefix("xna")
        var watchdog: Task<Void, Never>?
        if usesDotNet {
            logLine(String(localized: "Skipping .NET precompilation, which hangs under Wine."))
            let prefix = b.url.path
            watchdog = Task.detached {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(4))
                    DotNetPrecompile.stop(inPrefix: prefix)
                }
            }
        }
        let code = await Shell.run(tricks, ["-q", verb], environment: env(b),
                                   onStart: { process in MainActor.assumeIsolated { self.running[b.id] = process } },
                                   onOutput: appendLog)
        watchdog?.cancel()
        running[b.id] = nil
        await Shell.run(wine.wineserver, ["-w"], environment: env(b), onOutput: appendLog)
        // Some Winetricks verbs switch the Windows version and do not switch it back if they fail.
        let version = (bottle(b.id) ?? b).config.windowsVersion.rawValue
        await Shell.run(wine.wine, ["winecfg", "-v", version], environment: env(b), onOutput: appendLog)
        if !keepBusy { busy[b.id] = nil }
        if cancelled.contains(b.id) {
            if !keepBusy { cancelled.remove(b.id) }
            return false
        }
        if code == 0 {
            done(b, String(localized: "\(verb) installed."))
        } else {
            fail(b, String(localized: "\(verb) failed (code \(Int(code))). Check the log."))
        }
        return code == 0
    }
}

/// Finds the .NET precompile processes of one bottle and stops them.
enum DotNetPrecompile {
    /// The bottle path as the kernel reports it (realpath keeps /private, unlike resolvingSymlinksInPath).
    static func canonical(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    static func stop(inPrefix rawPrefix: String) {
        let prefix = canonical(rawPrefix)
        let listing = capture("/bin/ps", ["-axo", "pid=,command="])
        let pids = listing.split(whereSeparator: \.isNewline).compactMap { line -> String? in
            let text = String(line)
            guard text.range(of: #"\\(mscorsvw|ngen)\.exe"#, options: [.regularExpression, .caseInsensitive]) != nil
            else { return nil }
            return text.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init)
        }
        guard !pids.isEmpty else { return }
        // Wine processes run with their working directory inside their bottle (drive_c/windows).
        let cwd = capture("/usr/sbin/lsof", ["-a", "-d", "cwd", "-Fn", "-p", pids.joined(separator: ",")])
        var pid: Int32?
        for line in cwd.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("p") { pid = Int32(line.dropFirst()) }
            else if line.hasPrefix("n"), let p = pid, String(line.dropFirst()).hasPrefix(prefix + "/") {
                kill(p, SIGKILL)
            }
        }
    }

    private static func capture(_ path: String, _ args: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
