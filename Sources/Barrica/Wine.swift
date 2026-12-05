import Foundation

/// Dónde está Wine y Winetricks, y con qué variables de entorno se lanzan.
struct WineEnvironment {
    let bin: URL
    let winetricks: URL?

    var wine: URL { bin.appendingPathComponent("wine") }
    var wineserver: URL { bin.appendingPathComponent("wineserver") }

    static let appCandidates = [
        "/Applications/Wine Stable.app",
        "/Applications/Wine Staging.app",
        "/Applications/Wine Devel.app",
        NSHomeDirectory() + "/Applications/Wine Stable.app",
    ]

    static func detect() -> WineEnvironment? {
        let fm = FileManager.default
        for app in appCandidates {
            let bin = URL(fileURLWithPath: app).appendingPathComponent("Contents/Resources/wine/bin")
            if fm.isExecutableFile(atPath: bin.appendingPathComponent("wine").path) {
                let tricks = ["/opt/homebrew/bin/winetricks", "/usr/local/bin/winetricks"]
                    .first { fm.isExecutableFile(atPath: $0) }
                    .map { URL(fileURLWithPath: $0) }
                return WineEnvironment(bin: bin, winetricks: tricks)
            }
        }
        return nil
    }

    /// Entorno para un proceso de Wine en una botella.
    /// `extraOverrides` se antepone a los overrides fijos (p. ej. para no pedir Mono/Gecko al crear).
    func environment(prefix: URL, verbose: Bool, extraOverrides: String? = nil) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = prefix.path
        env["WINE"] = wine.path
        env["WINESERVER"] = wineserver.path
        env["MVK_CONFIG_LOG_LEVEL"] = verbose ? "2" : "0"
        if verbose { env.removeValue(forKey: "WINEDEBUG") } else { env["WINEDEBUG"] = "-all" }
        // winemenubuilder crea accesos y asociaciones de archivos fuera de la botella: lo desactivamos.
        var overrides = "winemenubuilder.exe=d"
        if let extra = extraOverrides { overrides = extra + ";" + overrides }
        env["WINEDLLOVERRIDES"] = overrides
        env["PATH"] = [bin.path, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
            .joined(separator: ":")
        return env
    }
}

/// Lanza un proceso y va pasando su salida (stdout + stderr) al hilo principal.
enum Shell {
    @discardableResult
    static func run(_ executable: URL,
                    _ arguments: [String],
                    environment: [String: String],
                    directory: URL? = nil,
                    onOutput: @escaping @MainActor (String) -> Void) async -> Int32 {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.environment = environment
            if let directory { process.currentDirectoryURL = directory }
            process.standardInput = FileHandle.nullDevice

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            let reader = pipe.fileHandleForReading
            reader.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil; return }
                let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r", with: "")
                DispatchQueue.main.async { MainActor.assumeIsolated { onOutput(text) } }
            }
            process.terminationHandler = { proc in
                let status = proc.terminationStatus
                // Deja un momento para leer lo último que quede en la tubería.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    reader.readabilityHandler = nil
                    continuation.resume(returning: status)
                }
            }
            do {
                try process.run()
            } catch {
                reader.readabilityHandler = nil
                let message = "No se pudo iniciar \(executable.lastPathComponent): \(error.localizedDescription)\n"
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { onOutput(message) }
                    continuation.resume(returning: -1)
                }
            }
        }
    }
}

/// Acumula texto desde callbacks del hilo principal.
@MainActor final class OutputBuffer {
    var text = ""
    func append(_ s: String) { text += s }
}
