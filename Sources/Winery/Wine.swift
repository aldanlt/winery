import Foundation

/// Where Wine and Winetricks live, and the environment they run with.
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

    /// Environment for a Wine process in a bottle.
    /// `extraOverrides` goes before the fixed overrides (e.g. to skip Mono/Gecko during setup).
    func environment(prefix: URL, verbose: Bool, extraOverrides: String? = nil) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = prefix.path
        env["WINE"] = wine.path
        env["WINESERVER"] = wineserver.path
        env["MVK_CONFIG_LOG_LEVEL"] = verbose ? "2" : "0"
        if verbose { env.removeValue(forKey: "WINEDEBUG") } else { env["WINEDEBUG"] = "-all" }
        // winemenubuilder creates shortcuts and file associations outside the bottle: turn it off.
        var overrides = "winemenubuilder.exe=d"
        if let extra = extraOverrides { overrides = extra + ";" + overrides }
        env["WINEDLLOVERRIDES"] = overrides
        // Winetricks otherwise asks GitHub for its latest version on every run.
        env["WINETRICKS_LATEST_VERSION_CHECK"] = "disabled"
        env["W_CACHE"] = BundledInstallers.cache.path
        // DXVK: compile shaders in the background (less stutter) and do not write logs into the game folder.
        env["DXVK_ASYNC"] = "1"
        if !verbose { env["DXVK_LOG_LEVEL"] = "none" }
        env["PATH"] = [bin.path, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
            .joined(separator: ":")
        return env
    }
}

/// Runs a process and streams its output (stdout + stderr) to the main thread.
enum Shell {
    @discardableResult
    static func run(_ executable: URL,
                    _ arguments: [String],
                    environment: [String: String],
                    directory: URL? = nil,
                    onStart: (@MainActor (Process) -> Void)? = nil,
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
                // Give the pipe a moment to deliver its last bytes.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    reader.readabilityHandler = nil
                    continuation.resume(returning: status)
                }
            }
            do {
                try process.run()
                // This closure can run on any thread: hand the process to the main actor like the output.
                if let onStart { DispatchQueue.main.async { MainActor.assumeIsolated { onStart(process) } } }
            } catch {
                reader.readabilityHandler = nil
                let message = String(localized: "Could not start \(executable.lastPathComponent): \(error.localizedDescription)") + "\n"
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { onOutput(message) }
                    continuation.resume(returning: -1)
                }
            }
        }
    }
}

/// Collects text from main-thread callbacks.
@MainActor final class OutputBuffer {
    var text = ""
    func append(_ s: String) { text += s }
}
