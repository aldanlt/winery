import AppKit
import Foundation

@MainActor
final class BottleStore: ObservableObject {
    static let shared = BottleStore()

    @Published var bottles: [Bottle] = []
    @Published var log = ""
    /// Botella → qué está haciendo (para mostrar progreso).
    @Published var busy: [String: String] = [:]
    /// Archivos abiertos desde el Finder que esperan a que elijas botella.
    @Published var pendingOpen: [URL] = []
    @Published var wine: WineEnvironment? = WineEnvironment.detect()
    @Published var verbose = UserDefaults.standard.bool(forKey: "verbose") {
        didSet { UserDefaults.standard.set(verbose, forKey: "verbose") }
    }

    let root: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Barrica/Bottles", isDirectory: true)

    init() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        reload()
    }

    func bottle(_ id: String) -> Bottle? { bottles.first { $0.id == id } }

    func reload() {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        bottles = dirs.compactMap(Bottle.load).sorted { $0.config.created < $1.config.created }
    }

    func redetectWine() { wine = WineEnvironment.detect() }

    // MARK: - Registro

    func appendLog(_ text: String) {
        log += text
        if log.count > 300_000 { log = String(log.suffix(200_000)) }
    }

    func logLine(_ line: String) {
        if !log.isEmpty && !log.hasSuffix("\n") { log += "\n" }
        appendLog(line + "\n")
    }

    private func env(_ b: Bottle, extraOverrides: String? = nil) -> [String: String] {
        wine?.environment(prefix: b.url, verbose: verbose, extraOverrides: extraOverrides) ?? [:]
    }

    // MARK: - Botellas

    /// Crea la carpeta al momento (para que aparezca en la lista) e inicializa Wine en segundo plano.
    @discardableResult
    func create(name: String, version: WindowsVersion) -> Bottle {
        let slug = name.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(24)
        let dir = root.appendingPathComponent("\(slug.isEmpty ? "botella" : String(slug))-\(UUID().uuidString.prefix(6))",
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
        busy[b.id] = "Creando la botella…"
        logLine("▶︎ [\(b.config.name)] Creando botella (\(b.config.windowsVersion.label))…")
        // mscoree/mshtml vacíos: no abre los diálogos de Mono y Gecko al crearla.
        let code = await Shell.run(wine.wine, ["wineboot", "--init"],
                                   environment: env(b, extraOverrides: "mscoree,mshtml="), onOutput: appendLog)
        await Shell.run(wine.wine, ["winecfg", "-v", b.config.windowsVersion.rawValue],
                        environment: env(b), onOutput: appendLog)
        await Shell.run(wine.wineserver, ["-w"], environment: env(b), onOutput: appendLog)
        busy[b.id] = nil
        logLine(code == 0 && b.isInitialized
                ? "■ [\(b.config.name)] Botella lista."
                : "✖︎ [\(b.config.name)] La botella no se creó bien (código \(code)).")
        objectWillChange.send()
    }

    func delete(_ b: Bottle) async {
        if let wine {
            await Shell.run(wine.wineserver, ["-k"], environment: env(b), onOutput: { _ in })
        }
        do {
            try FileManager.default.trashItem(at: b.url, resultingItemURL: nil)
            logLine("■ [\(b.config.name)] Botella enviada a la Papelera.")
        } catch {
            logLine("✖︎ [\(b.config.name)] No se pudo eliminar: \(error.localizedDescription)")
        }
        reload()
    }

    func update(_ b: Bottle) {
        b.save()
        if let i = bottles.firstIndex(where: { $0.id == b.id }) { bottles[i] = b }
    }

    func rename(_ b: Bottle, to name: String) {
        var copy = b
        copy.config.name = name
        update(copy)
    }

    func setWindowsVersion(_ b: Bottle, _ version: WindowsVersion) async {
        guard let wine else { return }
        var copy = b
        copy.config.windowsVersion = version
        update(copy)
        busy[b.id] = "Cambiando a \(version.label)…"
        await Shell.run(wine.wine, ["winecfg", "-v", version.rawValue], environment: env(b), onOutput: appendLog)
        busy[b.id] = nil
        logLine("■ [\(b.config.name)] Versión de Windows: \(version.label).")
    }

    // MARK: - Programas

    /// Abre un archivo de Windows en la botella según su tipo.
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

    /// Lanza algo en la botella sin bloquear la interfaz.
    func launch(_ args: [String], in b: Bottle, directory: URL? = nil, title: String) {
        guard let wine else { return }
        logLine("▶︎ [\(b.config.name)] \(title)")
        let environment = env(b)
        Task {
            let code = await Shell.run(wine.wine, args, environment: environment, directory: directory,
                                       onOutput: appendLog)
            logLine("■ [\(b.config.name)] \(title) se cerró (código \(code)).")
        }
    }

    func killAll(_ b: Bottle) {
        guard let wine else { return }
        let environment = env(b)
        Task {
            await Shell.run(wine.wineserver, ["-k"], environment: environment, onOutput: appendLog)
            logLine("■ [\(b.config.name)] Se cerraron todos los programas de la botella.")
        }
    }

    func pin(_ file: URL, in b: Bottle) {
        var copy = b
        guard !copy.config.pinned.contains(where: { $0.path == file.path }) else { return }
        copy.config.pinned.append(PinnedProgram(name: file.deletingPathExtension().lastPathComponent, path: file.path))
        update(copy)
    }

    func unpin(_ p: PinnedProgram, in b: Bottle) {
        var copy = b
        copy.config.pinned.removeAll { $0.id == p.id }
        update(copy)
    }

    /// Accesos directos (.lnk) que los instaladores dejan en el menú Inicio de la botella.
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

    // MARK: - Requisitos (Winetricks)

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
    func install(_ verb: String, in b: Bottle) async -> Bool {
        guard let wine, let tricks = wine.winetricks else { return false }
        busy[b.id] = "Instalando \(verb)…"
        logLine("▶︎ [\(b.config.name)] winetricks \(verb)")
        let code = await Shell.run(tricks, ["-q", verb], environment: env(b), onOutput: appendLog)
        await Shell.run(wine.wineserver, ["-w"], environment: env(b), onOutput: appendLog)
        busy[b.id] = nil
        logLine(code == 0 ? "■ [\(b.config.name)] \(verb) instalado."
                          : "✖︎ [\(b.config.name)] \(verb) falló (código \(code)). Mira el registro.")
        return code == 0
    }
}
