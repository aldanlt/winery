import CryptoKit
import Foundation

/// Uses the redistributable installers that ship inside a program folder instead of downloading them.
///
/// - An installer that is byte-for-byte the file Winetricks downloads (same SHA-256) is copied into the
///   Winetricks cache, so Winetricks installs it the usual way, with all its fixes, without downloading.
/// - Visual C++, DirectX and OpenAL installers of other builds are installed directly, applying the same
///   DLL overrides Winetricks would.
/// - Anything else is left to Winetricks.
enum BundledInstallers {
    /// Winetricks' download cache. Passed to Winetricks as W_CACHE so both always agree.
    static var cache: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/winetricks", isDirectory: true)
    }

    struct Official: Hashable { let package: String; let file: String }

    /// SHA-256 → cache location of every file Winetricks downloads, read from the Winetricks script itself
    /// so it always matches the installed version.
    static func officialFiles(winetricks: URL) -> [String: Official] {
        let path = DotNetPrecompile.canonical(winetricks.path)
        guard let script = try? String(contentsOfFile: path, encoding: .utf8) else { return [:] }
        let sha = try! NSRegularExpression(pattern: "^[0-9a-f]{64}$")
        func isSHA(_ s: String) -> Bool { sha.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
        var result: [String: Official] = [:]
        var function: String?
        for raw in script.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if raw.hasPrefix("load_"), let paren = raw.firstIndex(of: "(") {
                function = String(raw[raw.index(raw.startIndex, offsetBy: 5)..<paren])
                continue
            }
            if raw.hasPrefix("}") { function = nil; continue }
            var tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let first = tokens.first, first == "w_download" || first == "w_download_to" else { continue }
            tokens.removeFirst()
            let package: String?
            if first == "w_download_to" {
                guard !tokens.isEmpty else { continue }
                package = tokens.removeFirst()
            } else {
                package = function
            }
            guard let package, !package.contains("$"), tokens.count >= 2, isSHA(tokens[1]) else { continue }
            let url = tokens[0]
            let name = tokens.count >= 3 ? tokens[2] : String(url.split(separator: "/").last ?? "")
                .components(separatedBy: "?")[0]
            guard !name.isEmpty, !name.contains("$"), !url.contains("$") || tokens.count >= 3 else { continue }
            result[tokens[1]] = Official(package: package, file: name.trimmingCharacters(in: CharacterSet(charactersIn: "\"'")))
        }
        return result
    }

    static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 8 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Copies the installers that are identical to Winetricks' downloads into its cache.
    /// Returns the files that were recognised.
    static func seedCache(with files: [URL], winetricks: URL) -> [URL: Official] {
        let official = officialFiles(winetricks: winetricks)
        let fm = FileManager.default
        var seeded: [URL: Official] = [:]
        for file in files {
            guard let sum = sha256(of: file), let target = official[sum] else { continue }
            let dir = cache.appendingPathComponent(target.package, isDirectory: true)
            let dest = dir.appendingPathComponent(target.file)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: dest.path) {
                // On APFS this is a clone: instant and takes no extra space.
                guard (try? fm.copyItem(at: file, to: dest)) != nil else { continue }
            }
            seeded[file] = target
        }
        return seeded
    }

    // MARK: - Direct installs

    enum Direct {
        case vcredist(verb: String, installers: [URL])
        case directx(cabs: [URL])
        case openal(installer: URL)
    }

    /// How a verb can be installed straight from the folder's files, if it can.
    static func direct(verb: String, files: [URL]) -> Direct? {
        if verb.hasPrefix("vcrun") {
            let exes = files.filter { $0.pathExtension.lowercased() == "exe" }
            return exes.isEmpty ? nil : .vcredist(verb: verb, installers: exes)
        }
        if verb == "d3dx9" {
            // Games ship the DirectX redistributable unpacked: DXSETUP.exe next to one .cab per DLL.
            var cabs: [URL] = []
            for dir in Set(files.map { $0.deletingLastPathComponent() }) {
                let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
                cabs += names.filter {
                    let n = $0.lowercased()
                    return n.hasSuffix(".cab") && n.contains("d3dx9")
                }.map { dir.appendingPathComponent($0) }
            }
            return cabs.isEmpty ? nil : .directx(cabs: cabs.sorted { $0.path < $1.path })
        }
        if verb == "openal", let exe = files.first(where: { $0.lastPathComponent.lowercased().hasPrefix("oalinst") }) {
            return .openal(installer: exe)
        }
        return nil
    }

    /// The DLL overrides Winetricks sets for each Visual C++ verb.
    static func vcOverrides(_ verb: String) -> [String] {
        switch verb {
        case "vcrun2005": return ["atl80", "msvcm80", "msvcp80", "msvcr80", "vcomp"]
        case "vcrun2008": return ["atl90", "msvcm90", "msvcp90", "msvcr90", "vcomp90"]
        case "vcrun2010": return ["msvcp100", "msvcr100", "vcomp100", "atl100"]
        case "vcrun2012": return ["atl110", "msvcp110", "msvcr110", "vcomp110"]
        case "vcrun2013": return ["atl120", "msvcp120", "msvcr120", "vcomp120"]
        default: // 2015–2022 share one runtime
            return ["concrt140", "msvcp140", "msvcp140_1", "msvcp140_2", "msvcp140_atomic_wait",
                    "msvcp140_codecvt_ids", "vcamp140", "vccorlib140", "vcomp140", "vcruntime140", "vcruntime140_1"]
        }
    }

    static let d3dx9Overrides = (24...43).map { "d3dx9_\($0)" }

    static func is64Bit(_ url: URL) -> Bool {
        let n = url.lastPathComponent.lowercased()
        return n.contains("x64") || n.contains("amd64") || n.contains("64bit")
    }

    /// A .reg file that sets DLL overrides, in the bottle's temp folder. Returns its Windows path.
    /// `mode` nil removes the overrides.
    static func writeOverrides(_ dlls: [String], mode: String?, in bottle: URL) -> String? {
        let temp = bottle.appendingPathComponent("drive_c/windows/temp", isDirectory: true)
        try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        let name = "winery-overrides-\(UUID().uuidString.prefix(8)).reg"
        var text = "REGEDIT4\r\n\r\n[HKEY_CURRENT_USER\\Software\\Wine\\DllOverrides]\r\n"
        for dll in dlls { text += "\"\(dll)\"=" + (mode.map { "\"\($0)\"" } ?? "-") + "\r\n" }
        guard (try? text.write(to: temp.appendingPathComponent(name), atomically: true, encoding: .utf8)) != nil
        else { return nil }
        return "C:\\windows\\temp\\\(name)"
    }

    /// Records a verb in winetricks.log so Winery and Winetricks list it as installed.
    static func markInstalled(_ verb: String, in bottle: URL) {
        let log = bottle.appendingPathComponent("winetricks.log")
        let existing = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        guard !existing.split(separator: "\n").contains(Substring(verb)) else { return }
        let text = (existing.isEmpty || existing.hasSuffix("\n") ? existing : existing + "\n") + verb + "\n"
        try? text.write(to: log, atomically: true, encoding: .utf8)
    }
}
