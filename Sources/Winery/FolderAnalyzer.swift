import Foundation

/// A requirement found in a folder, with the Winetricks verb that installs it.
struct DetectedRequirement: Identifiable, Hashable, Sendable {
    let verb: String
    var reasons: [String]
    /// False when the only evidence is a bundled installer for something big and rarely needed (.NET, XNA).
    var recommended: Bool
    /// Installers for this requirement that ship inside the folder.
    var installers: [URL] = []
    var id: String { verb }
    var name: String {
        Catalog.groups.flatMap(\.items).first { $0.verb == verb }?.name ?? verb
    }
}

struct FolderAnalysis: Sendable {
    let folder: URL
    /// Candidate executables, most likely first.
    let candidates: [URL]
    let requirements: [DetectedRequirement]
    var main: URL? { candidates.first }

    func relativePath(_ url: URL) -> String {
        let base = folder.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        return path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : url.lastPathComponent
    }
}

/// Inspects a Windows program folder without running anything: finds the main executable
/// and the requirements it needs (from the DLLs it imports, the redistributable installers
/// it ships with and its .NET configuration).
enum FolderAnalyzer {
    static let maxDepth = 4

    /// Folders that usually hold redistributable installers, not the program.
    static let redistDirs: Set<String> = [
        "_commonredist", "commonredist", "redist", "_redist", "redists", "redistributables", "directx",
        "vcredist", "dotnet", "support", "__installer", "installers", "prereqs", "prerequisites",
        "easyanticheat", "battleye", "_installer", "dependencies",
    ]

    static let skipExe = try! NSRegularExpression(
        pattern: #"^(unins|uninst|setup|install|vc_?redist|vcredist|visualcpp|dxsetup|dxwebsetup|directx|dotnet|ndp\d|oalinst|openal|physx|ue4prereq|ueprereq|crashreport|crashpad|unitycrashhandler|easyanticheat|eac_|launcherpatcher|updater|redist|xnafx|windowsdesktop-runtime|dotnet-runtime)|crash|redist|uninst|setup"#,
        options: [.caseInsensitive])

    static func analyze(_ folder: URL) -> FolderAnalysis {
        let fm = FileManager.default
        var exes: [(url: URL, depth: Int, inRedist: Bool)] = []
        var files: [(url: URL, inRedist: Bool)] = []

        let baseDepth = folder.standardizedFileURL.pathComponents.count
        if let e = fm.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                 options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let url as URL in e {
                let comps = url.standardizedFileURL.pathComponents
                let depth = comps.count - baseDepth - 1
                if depth > maxDepth { e.skipDescendants(); continue }
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir {
                    // Unity/Unreal data folders hold thousands of files and no useful .exe.
                    if url.lastPathComponent.hasSuffix("_Data") || url.lastPathComponent == "Content" {
                        e.skipDescendants()
                    }
                    continue
                }
                let inRedist = comps.dropFirst(baseDepth).dropLast().contains { redistDirs.contains($0.lowercased()) }
                files.append((url, inRedist))
                if url.pathExtension.lowercased() == "exe" { exes.append((url, depth, inRedist)) }
            }
        }

        // 1. Main executable
        let folderKey = normalized(folder.lastPathComponent)
        let names = Set(exes.map { $0.url.deletingPathExtension().lastPathComponent.lowercased() })
        var scored: [(URL, Int)] = []
        for exe in exes where !exe.inRedist {
            let name = exe.url.deletingPathExtension().lastPathComponent
            let range = NSRange(name.startIndex..., in: name)
            if skipExe.firstMatch(in: name, range: range) != nil { continue }
            var score = -15 * exe.depth
            let dir = exe.url.deletingLastPathComponent()
            if fm.fileExists(atPath: dir.appendingPathComponent(name + "_Data").path) { score += 100 } // Unity
            if name.hasSuffix("-Win64-Shipping") || name.hasSuffix("-Win32-Shipping") {
                score += 30 // Unreal: the real executable
            } else if exe.depth == 0 && names.contains(where: { $0.hasPrefix(name.lowercased() + "-win") }) {
                score += 60 // Unreal: the launcher at the root
            }
            let key = normalized(name)
            if !key.isEmpty && !folderKey.isEmpty && (folderKey.contains(key) || key.contains(folderKey)) { score += 30 }
            if let pe = PEFile.parse(exe.url) {
                score += pe.isGUI ? 20 : -10
            } else {
                score -= 50
            }
            let size = (try? exe.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            score += min(20, size / 5_000_000)
            scored.append((exe.url, score))
        }
        let candidates = scored.sorted { $0.1 > $1.1 }.map(\.0)

        // 2. Requirements
        var found: [String: [String]] = [:]
        var strong: Set<String> = []
        var bundled: [String: [URL]] = [:]
        func add(_ verb: String, _ reason: String, strongEvidence: Bool = true) {
            if !(found[verb]?.contains(reason) ?? false) { found[verb, default: []].append(reason) }
            if strongEvidence { strong.insert(verb) }
        }

        // 2a. Bundled redistributable installers (by file name).
        for f in files {
            let ext = f.url.pathExtension.lowercased()
            guard ext == "exe" || ext == "msi" else { continue }
            // The year is often only in the folder name: _CommonRedist/vcredist/2010/vcredist_x64.exe
            let name = f.url.standardizedFileURL.pathComponents.suffix(3).joined(separator: "/").lowercased()
            let label = String(localized: "Includes \(f.url.lastPathComponent)")
            for verb in verbs(forInstaller: name) {
                bundled[verb, default: []].append(f.url)
                // Repacks often ship the same generic redistributables with every program.
                // .NET and XNA are big, slow to install under Wine and rarely needed, so they stay optional.
                let heavy = verb.hasPrefix("dotnet") || verb.hasPrefix("xna")
                add(verb, label, strongEvidence: !heavy)
            }
        }

        // 2b. DLLs imported by the main executable and its sibling DLLs that are not bundled.
        if let main = candidates.first {
            let dir = main.deletingLastPathComponent()
            let local = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
            let bundled = Set(local.map { $0.lowercased() })
            var binaries = [main]
            binaries += local.filter { $0.lowercased().hasSuffix(".dll") }.prefix(60).map { dir.appendingPathComponent($0) }
            for bin in binaries {
                guard let pe = PEFile.parse(bin) else { continue }
                for dll in pe.imports where !bundled.contains(dll) {
                    if let verb = verb(forImport: dll) { add(verb, String(localized: "\(bin.lastPathComponent) uses \(dll)")) }
                }
            }

            // 2c. .NET
            if let pe = PEFile.parse(main), pe.isDotNet {
                if let data = try? Data(contentsOf: main, options: .mappedIfSafe) {
                    if data.range(of: Data("v2.0.50727".utf8)) != nil {
                        add("dotnet35", String(localized: "\(main.lastPathComponent) is a .NET 2.0/3.5 program"))
                    } else {
                        add("dotnet48", String(localized: "\(main.lastPathComponent) is a .NET Framework 4 program"))
                    }
                    if data.range(of: Data("Microsoft.Xna.Framework".utf8)) != nil {
                        add("xna40", String(localized: "\(main.lastPathComponent) uses XNA"))
                    }
                }
            }
            let runtimeConfig = dir.appendingPathComponent(main.deletingPathExtension().lastPathComponent + ".runtimeconfig.json")
            if let data = try? Data(contentsOf: runtimeConfig),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let options = json["runtimeOptions"] as? [String: Any] {
                var frameworks = options["frameworks"] as? [[String: Any]] ?? []
                if let f = options["framework"] as? [String: Any] { frameworks.append(f) }
                for f in frameworks {
                    guard let name = f["name"] as? String, let version = f["version"] as? String,
                          let major = version.split(separator: ".").first.flatMap({ Int($0) }) else { continue }
                    if name == "Microsoft.WindowsDesktop.App" { add("dotnetdesktop\(major)", String(localized: "Requires \(name) \(version)")) }
                    else if name == "Microsoft.NETCore.App" && !frameworks.contains(where: { ($0["name"] as? String) == "Microsoft.WindowsDesktop.App" }) {
                        add("dotnet\(major)", String(localized: "Requires \(name) \(version)"))
                    }
                }
            }
        }

        // dotnet48 already covers dotnet40.
        if found["dotnet48"] != nil, let r = found.removeValue(forKey: "dotnet40") {
            found["dotnet48"]! += r
            if strong.contains("dotnet40") { strong.insert("dotnet48") }
            // Winetricks' dotnet48 installs dotnet40 first, so its installer is still useful.
            bundled["dotnet48", default: []] += bundled.removeValue(forKey: "dotnet40") ?? []
        }

        let order = Catalog.groups.flatMap(\.items).map(\.verb)
        let requirements = found.map { DetectedRequirement(verb: $0.key, reasons: $0.value, recommended: strong.contains($0.key),
                                                           installers: bundled[$0.key] ?? []) }
            .sorted { (order.firstIndex(of: $0.verb) ?? 99, $0.verb) < (order.firstIndex(of: $1.verb) ?? 99, $1.verb) }
        return FolderAnalysis(folder: folder, candidates: candidates, requirements: requirements)
    }

    static func normalized(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Known redistributable installers → Winetricks verbs (official versions).
    static func verbs(forInstaller name: String) -> [String] {
        func has(_ p: String) -> Bool { name.range(of: p, options: .regularExpression) != nil }
        if has(#"vc_?redist|vcredist|visualcpp|vc_runtime|msvc.*redist"#) {
            if has("2005") { return ["vcrun2005"] }
            if has("2008") { return ["vcrun2008"] }
            if has("2010") { return ["vcrun2010"] }
            if has("2012") { return ["vcrun2012"] }
            if has("2013") { return ["vcrun2013"] }
            return ["vcrun2022"] // 2015–2022 or "all in one" packs
        }
        if has(#"dxwebsetup|dxsetup|directx"#) { return ["d3dx9"] }
        if has(#"ndp48|dotnetfx48|ndp481"#) { return ["dotnet48"] }
        if has(#"ndp472|dotnetfx472"#) { return ["dotnet472"] }
        if has(#"ndp462|dotnetfx462"#) { return ["dotnet462"] }
        if has(#"ndp45|dotnetfx45"#) { return ["dotnet45"] }
        if has(#"dotnetfx40|ndp40|dotnetfx4\b"#) { return ["dotnet40"] }
        if has(#"dotnetfx35|dotnetfx3"#) { return ["dotnet35"] }
        if let m = name.range(of: #"windowsdesktop-runtime-(\d+)"#, options: .regularExpression) {
            let v = name[m].split(separator: "-").last.map(String.init) ?? ""
            if !v.isEmpty { return ["dotnetdesktop\(v)"] }
        }
        if let m = name.range(of: #"dotnet-runtime-(\d+)"#, options: .regularExpression) {
            let v = name[m].split(separator: "-").last.map(String.init) ?? ""
            if !v.isEmpty { return ["dotnet\(v)"] }
        }
        if has("xnafx40") { return ["xna40"] }
        if has("xnafx31") { return ["xna31"] }
        if has(#"oalinst|openal"#) { return ["openal"] }
        if has("physx") { return ["physx"] }
        return []
    }

    /// Imported DLLs that Wine does not fully provide → Winetricks verbs.
    static func verb(forImport dll: String) -> String? {
        switch dll {
        case "msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll", "msvcp140_1.dll", "msvcp140_2.dll",
             "concrt140.dll", "vcomp140.dll": return "vcrun2022"
        case "msvcr120.dll", "msvcp120.dll", "vcomp120.dll": return "vcrun2013"
        case "msvcr110.dll", "msvcp110.dll": return "vcrun2012"
        case "msvcr100.dll", "msvcp100.dll": return "vcrun2010"
        case "msvcr90.dll", "msvcp90.dll": return "vcrun2008"
        case "msvcr80.dll", "msvcp80.dll": return "vcrun2005"
        case "mfc140.dll", "mfc140u.dll": return "mfc140"
        case "mfc120.dll", "mfc120u.dll": return "mfc120"
        case "mfc100.dll", "mfc100u.dll": return "mfc100"
        case "mfc42.dll", "mfc42u.dll": return "mfc42"
        case "d3dcompiler_43.dll": return "d3dcompiler_43"
        case "openal32.dll": return "openal"
        case "physxloader.dll", "physx3_x86.dll", "physx3_x64.dll", "physx3common_x64.dll": return "physx"
        case "x3daudio1_7.dll", "xapofx1_5.dll": return "xact"
        default:
            if dll.hasPrefix("d3dx9_") { return "d3dx9" }
            if dll.hasPrefix("d3dx10_") { return "d3dx10" }
            if dll.hasPrefix("d3dx11_") { return "d3dx11_43" }
            if dll.hasPrefix("xactengine") { return "xact" }
            return nil
        }
    }
}

/// Minimal PE (Windows executable) header reader: imported DLLs, GUI subsystem and .NET.
struct PEFile {
    var imports: [String] = []
    var isGUI = false
    var isDotNet = false

    static func parse(_ url: URL) -> PEFile? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count > 0x40 else { return nil }
        func u16(_ o: Int) -> Int? { o >= 0 && o + 2 <= data.count ? Int(data[o]) | Int(data[o + 1]) << 8 : nil }
        func u32(_ o: Int) -> Int? {
            guard o >= 0, o + 4 <= data.count else { return nil }
            return Int(data[o]) | Int(data[o + 1]) << 8 | Int(data[o + 2]) << 16 | Int(data[o + 3]) << 24
        }
        guard u16(0) == 0x5A4D, let pe = u32(0x3C), u32(pe) == 0x0000_4550,
              let sections = u16(pe + 6), let optSize = u16(pe + 20) else { return nil }
        let opt = pe + 24
        guard let magic = u16(opt) else { return nil }
        let is64 = magic == 0x20B
        var info = PEFile()
        info.isGUI = u16(opt + 68) == 2
        let dirCount = u32(opt + (is64 ? 108 : 92)) ?? 0
        let dirs = opt + (is64 ? 112 : 96)
        let importRVA = dirCount > 1 ? (u32(dirs + 8) ?? 0) : 0
        info.isDotNet = dirCount > 14 && (u32(dirs + 14 * 8) ?? 0) != 0

        let sectionTable = opt + optSize
        func offset(_ rva: Int) -> Int? {
            for i in 0..<min(sections, 96) {
                let s = sectionTable + i * 40
                guard let vsize = u32(s + 8), let va = u32(s + 12), let rawSize = u32(s + 16), let raw = u32(s + 20) else { return nil }
                if rva >= va && rva < va + max(vsize, rawSize) { return rva - va + raw }
            }
            return nil
        }
        func cString(_ o: Int) -> String? {
            var end = o
            while end < data.count && end - o < 256 && data[end] != 0 { end += 1 }
            return end > o ? String(decoding: data[o..<end], as: UTF8.self) : nil
        }
        if importRVA != 0, var d = offset(importRVA) {
            for _ in 0..<512 {
                guard let nameRVA = u32(d + 12), nameRVA != 0 else { break }
                if let o = offset(nameRVA), let name = cString(o) { info.imports.append(name.lowercased()) }
                d += 20
            }
        }
        return info
    }
}
