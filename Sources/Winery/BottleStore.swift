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
        // Bottles made by older versions get the mouse fix for pointer-input programs too.
        for b in bottles where b.isInitialized { PointerFix.install(into: b.url) }
        refreshMacApps()
    }

    /// Rebuilds Mac apps made by an older Winery so their launcher matches this version.
    private func refreshMacApps() {
        guard let wine else { return }
        for b in bottles {
            for p in b.config.pinned {
                guard let path = p.macApp, MacShortcut.isOutdated(path) else { continue }
                MacShortcut.create(name: p.name, exe: URL(fileURLWithPath: p.path), bottle: b, wine: wine, replacing: path)
            }
        }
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
    func create(name: String, version: WindowsVersion, dxvk: Bool = DXVK.isAvailable) -> Bottle {
        let slug = name.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(24)
        let dir = root.appendingPathComponent("\(slug.isEmpty ? "bottle" : String(slug))-\(UUID().uuidString.prefix(6))",
                                              isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let bottle = Bottle(url: dir, config: BottleConfig(name: name, windowsVersion: version))
        bottle.save()
        bottles.append(bottle)
        Task {
            await initialize(bottle)
            if dxvk && bottle.isInitialized { await setDXVK(true, in: bottle) }
        }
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
            PointerFix.install(into: b.url)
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
            for p in b.config.pinned { MacShortcut.remove(p.macApp) }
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

    /// Changes the bottle's preset icon, its colour, or both (nil keeps the current one).
    func setIcon(_ symbol: String?, color: String?, in b: Bottle) {
        var copy = bottle(b.id) ?? b
        if let symbol { copy.config.icon = symbol }
        if let color { copy.config.iconColor = color }
        update(copy)
    }

    func rename(_ b: Bottle, to name: String) {
        var copy = bottle(b.id) ?? b
        copy.config.name = name
        update(copy)
    }

    /// Turns DirectX 10/11 through Vulkan (DXVK) on or off for a bottle.
    func setDXVK(_ on: Bool, in b: Bottle) async {
        guard let wine else { return }
        busy[b.id] = on ? String(localized: "Turning on DirectX 11 via Vulkan…") : String(localized: "Turning off DirectX 11 via Vulkan…")
        let environment = env(b)
        await Self.stopWine(wine, environment: environment, after: .seconds(3))
        var ok = true
        if on {
            ok = DXVK.copy(into: b.url)
        } else {
            DXVK.restore(in: b.url, wine: wine)
        }
        if ok, let reg = BundledInstallers.writeOverrides(DXVK.dlls, mode: on ? "native,builtin" : nil, in: b.url) {
            ok = await Shell.run(wine.wine, ["regedit", "/S", reg], environment: environment, onOutput: appendLog) == 0
            await Self.stopWine(wine, environment: environment, after: .seconds(5))
        }
        var copy = bottle(b.id) ?? b
        copy.config.dxvk = ok ? on : DXVK.isInstalled(in: b.url)
        update(copy)
        busy[b.id] = nil
        if !ok { fail(b, String(localized: "Could not change DirectX 11 via Vulkan.")) }
        else { done(b, on ? String(localized: "DirectX 11 via Vulkan is on.") : String(localized: "DirectX 11 via Vulkan is off.")) }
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
        case "exe", "com":
            // Through winerylaunch.exe, so programs that read the mouse as a pointer (Unity 6) get clicks.
            PointerFix.install(into: b.url)
            args = PointerFix.arguments(for: file, in: b.url) ?? [file.path]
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
            await disablePrecompileServices(b)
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

    /// A name no other app in the bottle uses: "Name", "Name 2", "Name 3"…
    func uniqueProgramName(_ base: String, in b: Bottle, excluding id: UUID? = nil) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = trimmed.isEmpty ? String(localized: "Program") : trimmed
        let taken = Set((bottle(b.id) ?? b).config.pinned.filter { $0.id != id }.map { $0.name.lowercased() })
        if !taken.contains(root.lowercased()) { return root }
        var n = 2
        while taken.contains("\(root) \(n)".lowercased()) { n += 1 }
        return "\(root) \(n)"
    }

    func isProgramNameTaken(_ name: String, in b: Bottle, excluding id: UUID?) -> Bool {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (bottle(b.id) ?? b).config.pinned.contains { $0.id != id && $0.name.lowercased() == key }
    }

    /// Renames an app in the bottle (and its Mac app). Returns false if the name is empty or already used.
    @discardableResult
    func renameProgram(_ p: PinnedProgram, to newName: String, in b: Bottle) -> Bool {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !isProgramNameTaken(name, in: b, excluding: p.id) else { return false }
        var copy = bottle(b.id) ?? b
        guard let i = copy.config.pinned.firstIndex(where: { $0.id == p.id }) else { return false }
        copy.config.pinned[i].name = name
        update(copy)
        if p.macApp != nil { createMacApp(for: copy.config.pinned[i], in: b, quiet: true) }
        return true
    }

    func pin(_ file: URL, in b: Bottle, name: String? = nil, macApp: Bool = false) {
        var copy = bottle(b.id) ?? b
        if !copy.config.pinned.contains(where: { $0.path == file.path }) {
            let unique = uniqueProgramName(name ?? file.deletingPathExtension().lastPathComponent, in: copy)
            copy.config.pinned.append(PinnedProgram(name: unique, path: file.path))
            update(copy)
        }
        if macApp, let p = (bottle(b.id) ?? copy).config.pinned.first(where: { $0.path == file.path }) {
            createMacApp(for: p, in: b)
        }
    }

    func unpin(_ p: PinnedProgram, in b: Bottle) {
        var copy = bottle(b.id) ?? b
        copy.config.pinned.removeAll { $0.id == p.id }
        update(copy)
        MacShortcut.remove(p.macApp)
    }

    /// Makes a Mac app (in ~/Applications/Winery) that opens the program with one click.
    func createMacApp(for p: PinnedProgram, in b: Bottle, quiet: Bool = false) {
        guard let wine, let current = bottle(b.id) else { return }
        guard let app = MacShortcut.create(name: p.name, exe: URL(fileURLWithPath: p.path), bottle: current, wine: wine,
                                           replacing: p.macApp) else {
            fail(b, String(localized: "Could not make the Mac app for “\(p.name)”."))
            return
        }
        var copy = current
        if let i = copy.config.pinned.firstIndex(where: { $0.id == p.id }) {
            copy.config.pinned[i].macApp = app.path
            update(copy)
        }
        if quiet { return }
        done(b, String(localized: "“\(p.name)” is now a Mac app: open it from Launchpad, Spotlight or the Dock."))
    }

    func removeMacApp(for p: PinnedProgram, in b: Bottle) {
        MacShortcut.remove(p.macApp)
        var copy = bottle(b.id) ?? b
        if let i = copy.config.pinned.firstIndex(where: { $0.id == p.id }) {
            copy.config.pinned[i].macApp = nil
            update(copy)
        }
    }

    // MARK: - Add folder

    /// Gets a program folder ready: optionally copies it into the bottle,
    /// installs its requirements with Winetricks and pins the main executable.
    func prepareFolder(_ folder: URL, main: URL?, verbs: [String], bundled: [String: [URL]] = [:],
                       copyIntoBottle: Bool, macApp: Bool = false, name: String? = nil, in b: Bottle) async {
        let title = folder.lastPathComponent
        let appName = name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? name! : title
        start(b, String(localized: "Preparing “\(title)”…"))
        var main = main

        // A folder that is already inside the bottle is used where it is.
        if copyIntoBottle && !folder.standardizedFileURL.path.hasPrefix(b.driveC.standardizedFileURL.path + "/") {
            busy[b.id] = String(localized: "Copying “\(title)”…")
            let games = b.driveC.appendingPathComponent("Games", isDirectory: true)
            let relativeMain = main.map { String($0.standardizedFileURL.path.dropFirst(folder.standardizedFileURL.path.count + 1)) }
            var dest = games.appendingPathComponent(title, isDirectory: true)
            // The same program added again: reuse its copy instead of making a duplicate.
            let reuse = Self.isCopy(of: folder, at: dest, main: relativeMain)
            var n = 2
            while !reuse && FileManager.default.fileExists(atPath: dest.path) {
                dest = games.appendingPathComponent("\(title) \(n)", isDirectory: true)
                n += 1
            }
            let target = dest
            if reuse {
                logLine(String(localized: "“\(title)” is already in this bottle: reusing it."))
            } else { do {
                try await Task.detached {
                    try FileManager.default.createDirectory(at: games, withIntermediateDirectories: true)
                    try FileManager.default.copyItem(at: folder, to: target)
                }.value
            } catch {
                busy[b.id] = nil
                fail(b, String(localized: "Could not copy “\(title)”: \(error.localizedDescription)"))
                return
            } }
            if let m = main {
                let base = folder.standardizedFileURL.path
                main = target.appendingPathComponent(String(m.standardizedFileURL.path.dropFirst(base.count + 1)))
            }
            if !reuse { done(b, String(localized: "Copied to C:\\Games\\\(target.lastPathComponent)")) }
        }

        cancelled.remove(b.id)
        var remaining = verbs
        var ranDirectly = false
        let usable = bundled.filter { verbs.contains($0.key) && !$0.value.isEmpty }
        if !usable.isEmpty {
            (remaining, ranDirectly) = await installBundled(usable, verbs: verbs, in: b)
        }
        var failed: [String] = []
        if !remaining.isEmpty && !cancelled.contains(b.id) {
            failed = await install(remaining, in: b, keepBusy: true)
        } else if ranDirectly {
            busy[b.id] = String(localized: "Finishing…")
            await finishWineSession(b)
        }
        busy[b.id] = nil
        if cancelled.contains(b.id) {
            cancelled.remove(b.id)
            return
        }

        if let main {
            pin(main, in: b, name: appName, macApp: macApp)
            let pinnedName = bottle(b.id)?.config.pinned.first { $0.path == main.path }?.name ?? appName
            done(b, String(localized: "“\(pinnedName)” is ready: open it from Programs with one click."))
        } else {
            done(b, String(localized: "No main file was chosen: open it with “Open File…”."))
        }
        if !failed.isEmpty {
            fail(b, String(localized: "Could not install: \(failed.joined(separator: ", ")). Check the log."))
        }
    }

    /// True when `dest` is an earlier copy of `folder` (same main file, same size), so it can be reused.
    static func isCopy(of folder: URL, at dest: URL, main relativeMain: String?) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: dest.path) else { return false }
        guard let rel = relativeMain else { return false }
        let a = folder.appendingPathComponent(rel), b = dest.appendingPathComponent(rel)
        let size = { (u: URL) in (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1 }
        return fm.fileExists(atPath: b.path) && size(a) == size(b)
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

    /// What Winetricks has installed. `winetricks list-installed` only prints winetricks.log, so read it directly.
    func installedComponents(_ b: Bottle) async -> Set<String> {
        guard b.isInitialized,
              let text = try? String(contentsOf: b.url.appendingPathComponent("winetricks.log"), encoding: .utf8)
        else { return [] }
        let verbs = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.range(of: #"^[a-z0-9][a-z0-9_\-]*$"#, options: .regularExpression) != nil }
        return Set(verbs)
    }

    @discardableResult
    func install(_ verb: String, in b: Bottle, keepBusy: Bool = false) async -> Bool {
        await install([verb], in: b, keepBusy: keepBusy).isEmpty && !cancelled.contains(b.id)
    }

    /// Installs several Winetricks verbs in a single run (one Wine start instead of one per verb).
    /// Returns the verbs that did not get installed.
    @discardableResult
    func install(_ verbs: [String], in b: Bottle, keepBusy: Bool = false) async -> [String] {
        guard let wine, let tricks = wine.winetricks, !verbs.isEmpty else { return verbs }
        let label = { (verb: String) -> String in
            if let i = verbs.firstIndex(of: verb), verbs.count > 1 {
                return String(localized: "Installing \(verb) (\(i + 1) of \(verbs.count))…")
            }
            return String(localized: "Installing \(verb)…")
        }
        busy[b.id] = label(verbs[0])
        start(b, "winetricks \(verbs.joined(separator: " "))")
        // The .NET installers precompile their libraries with ngen.exe / mscorsvw.exe, which spin
        // forever under Wine. Precompiling is only an optimisation, so stop those processes as they appear.
        var watchdog: Task<Void, Never>?
        if verbs.contains(where: { $0.hasPrefix("dotnet") || $0.hasPrefix("xna") }) {
            logLine(String(localized: "Skipping .NET precompilation, which hangs under Wine."))
            let prefix = b.url.path
            watchdog = Task.detached {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2))
                    DotNetPrecompile.stop(inPrefix: prefix)
                }
            }
        }
        let before = await installedComponents(b)
        let code = await Shell.run(tricks, ["-q"] + verbs, environment: env(b),
                                   onStart: { process in self.running[b.id] = process },
                                   onOutput: { text in
                                       self.appendLog(text)
                                       // "Executing load_<verb>" marks the start of each verb.
                                       if let r = text.range(of: #"Executing load_([a-z0-9_]+)"#, options: .regularExpression) {
                                           let verb = String(text[r].dropFirst("Executing load_".count))
                                           self.busy[b.id] = label(verb)
                                       }
                                   })
        watchdog?.cancel()
        running[b.id] = nil
        busy[b.id] = String(localized: "Finishing…")
        await finishWineSession(b)
        if !keepBusy { busy[b.id] = nil }

        let now = await installedComponents(b)
        let failed = verbs.filter { !now.contains($0) && !before.contains($0) }
        if cancelled.contains(b.id) {
            if !keepBusy { cancelled.remove(b.id) }
            return failed
        }
        for verb in verbs where !failed.contains(verb) { done(b, String(localized: "\(verb) installed.")) }
        if !failed.isEmpty {
            fail(b, String(localized: "\(failed.joined(separator: ", ")) failed (code \(Int(code))). Check the log."))
        }
        return failed
    }

    /// Installs requirements from the installers bundled in the folder. Installers identical to Winetricks'
    /// downloads go to its cache (Winetricks then installs them without downloading); Visual C++, DirectX and
    /// OpenAL builds are installed directly. Returns the verbs Winetricks still has to install.
    private func installBundled(_ bundled: [String: [URL]], verbs: [String], in b: Bottle) async -> (remaining: [String], ranDirectly: Bool) {
        guard let wine, let tricks = wine.winetricks else { return (verbs, false) }
        busy[b.id] = String(localized: "Checking the folder's installers…")
        let files = bundled.values.flatMap { $0 }
        let seeded = await Task.detached { BundledInstallers.seedCache(with: files, winetricks: tricks) }.value
        var remaining = verbs
        var ranDirectly = false
        for verb in verbs {
            guard let installers = bundled[verb], !cancelled.contains(b.id) else { continue }
            let official = installers.filter { seeded[$0] != nil }
            if !official.isEmpty {
                logLine(String(localized: "\(verb): using \(official.map(\.lastPathComponent).joined(separator: ", ")) from the folder (identical to Microsoft's, no download)."))
                continue // Winetricks installs it from its cache
            }
            guard let direct = BundledInstallers.direct(verb: verb, files: installers) else {
                logLine(String(localized: "\(verb): the folder's installer cannot be used directly; Winetricks will download it."))
                continue
            }
            busy[b.id] = String(localized: "Installing \(verb) from the folder…")
            start(b, String(localized: "\(verb) from the folder"))
            ranDirectly = true
            if await runDirect(direct, in: b) {
                BundledInstallers.markInstalled(verb, in: b.url)
                remaining.removeAll { $0 == verb }
                done(b, String(localized: "\(verb) installed."))
            } else if !cancelled.contains(b.id) {
                logLine(String(localized: "\(verb): the folder's installer failed; Winetricks will install it."))
            }
        }
        return (remaining, ranDirectly)
    }

    private func runDirect(_ direct: BundledInstallers.Direct, in b: Bottle) async -> Bool {
        guard let wine else { return false }
        let environment = env(b)
        let win64 = FileManager.default.fileExists(atPath: b.driveC.appendingPathComponent("windows/syswow64").path)
        let system32 = b.driveC.appendingPathComponent("windows/system32")
        let dlls32 = win64 ? b.driveC.appendingPathComponent("windows/syswow64") : system32
        func run(_ args: [String]) async -> Int32 {
            await Shell.run(wine.wine, args, environment: environment,
                            onStart: { process in self.running[b.id] = process }, onOutput: appendLog)
        }
        func overrides(_ dlls: [String], _ mode: String) async -> Bool {
            guard let reg = BundledInstallers.writeOverrides(dlls, mode: mode, in: b.url) else { return false }
            return await Shell.run(wine.wine, ["regedit", "/S", reg], environment: environment, onOutput: appendLog) == 0
        }
        defer { running[b.id] = nil }
        switch direct {
        case .vcredist(let verb, let installers):
            var ok = false
            for exe in installers where win64 || !BundledInstallers.is64Bit(exe) {
                if cancelled.contains(b.id) { return false }
                // 0 installed, 3010 installed (restart pending), 1638 a newer build is already there.
                let code = await run([exe.path, "/q", "/norestart"])
                if [0, 3010, 1638].contains(code) { ok = true } else {
                    logLine(String(localized: "\(exe.lastPathComponent) ended with code \(Int(code))."))
                }
            }
            return ok ? await overrides(BundledInstallers.vcOverrides(verb), "native,builtin") : false
        case .directx(let cabs):
            // What Winetricks' d3dx9 does, from the folder's cabinets: extract the DLLs and prefer them.
            guard let cabextract = ["/opt/homebrew/bin/cabextract", "/usr/local/bin/cabextract"]
                .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return false }
            var extracted = 0
            for cab in cabs {
                let name = cab.lastPathComponent.lowercased()
                let dest: URL
                if name.contains("x64") { guard win64 else { continue }; dest = system32 } else { dest = dlls32 }
                let code = await Shell.run(URL(fileURLWithPath: cabextract), ["-q", "-L", "-d", dest.path, "-F", "d3dx9*.dll", cab.path],
                                           environment: environment, onOutput: appendLog)
                if code == 0 { extracted += 1 }
            }
            return extracted > 0 ? await overrides(BundledInstallers.d3dx9Overrides, "native") : false
        case .openal(let installer):
            return await run([installer.path, "/silent"]) == 0
        }
    }

    /// After Winetricks: turn off the .NET precompile services, wait briefly for Wine to exit
    /// (services that never quit would otherwise block forever) and put the bottle's Windows
    /// version back only if a verb changed it.
    private func finishWineSession(_ b: Bottle) async {
        guard let wine else { return }
        let environment = env(b)
        await disablePrecompileServices(b)
        await Self.stopWine(wine, environment: environment, after: .seconds(5))
        let wanted = (bottle(b.id) ?? b).config.windowsVersion
        if WindowsVersion.current(in: b.url) != wanted {
            await Shell.run(wine.wine, ["winecfg", "-v", wanted.rawValue], environment: environment, onOutput: appendLog)
            await Self.stopWine(wine, environment: environment, after: .seconds(5))
        }
    }

    /// The .NET precompile services never finish under Wine and keep every session busy: switch them off.
    private func disablePrecompileServices(_ b: Bottle) async {
        guard let wine, DotNetPrecompile.servicesEnabled(in: b.url) else { return }
        for arch in ["32", "64"] {
            await Shell.run(wine.wine, ["reg", "add", #"HKLM\System\CurrentControlSet\Services\clr_optimization_v4.0.30319_"# + arch,
                                        "/v", "Start", "/t", "REG_DWORD", "/d", "4", "/f"],
                            environment: env(b), onOutput: { _ in })
        }
        DotNetPrecompile.stop(inPrefix: b.url.path)
    }

    /// `wineserver -w`, but never longer than `timeout`: then everything left in the bottle is stopped.
    static func stopWine(_ wine: WineEnvironment, environment: [String: String], after timeout: Duration) async {
        let waiter = Task.detached {
            await Shell.run(wine.wineserver, ["-w"], environment: environment, onOutput: { _ in })
        }
        let timer = Task.detached {
            try? await Task.sleep(for: timeout)
            return Task.isCancelled
        }
        // Whichever finishes first: if the timer does, kill the session (which also ends the waiter).
        Task.detached { _ = await waiter.value; timer.cancel() }
        if await timer.value == false {
            await Shell.run(wine.wineserver, ["-k"], environment: environment, onOutput: { _ in })
        }
        _ = await waiter.value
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

    /// True when the bottle's .NET precompile services are set to start with Wine. They never finish under
    /// Wine, so they keep every Wine session (and anything waiting for it) alive forever.
    static func servicesEnabled(in bottle: URL) -> Bool {
        guard let reg = try? String(contentsOf: bottle.appendingPathComponent("system.reg"), encoding: .utf8) else { return false }
        for arch in ["32", "64"] {
            guard let header = reg.range(of: #"Services\\clr_optimization_v4.0.30319_"# + arch + "]") else { continue }
            let body = reg[header.upperBound...].components(separatedBy: "\n\n").first ?? ""
            if !body.contains(#""Start"=dword:00000004"#) { return true }
        }
        return false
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
