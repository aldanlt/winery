import Foundation

enum WindowsVersion: String, CaseIterable, Codable, Identifiable {
    case win11, win10, win81, win8, win7, winxp
    var id: String { rawValue }
    var label: String {
        switch self {
        case .win11: return "Windows 11"
        case .win10: return "Windows 10"
        case .win81: return "Windows 8.1"
        case .win8: return "Windows 8"
        case .win7: return "Windows 7"
        case .winxp: return "Windows XP"
        }
    }

    /// The version a bottle is set to, read straight from its registry file (no need to start Wine).
    static func current(in bottle: URL) -> WindowsVersion? {
        guard let reg = try? String(contentsOf: bottle.appendingPathComponent("system.reg"), encoding: .utf8),
              let header = reg.range(of: #"[Software\\Microsoft\\Windows NT\\CurrentVersion]"#)
        else { return nil }
        let body = reg[header.upperBound...].components(separatedBy: "\n\n").first ?? ""
        guard let line = body.split(separator: "\n").first(where: { $0.hasPrefix(#""CurrentBuildNumber"="#) }),
              let build = Int(line.dropFirst(#""CurrentBuildNumber"=""#.count).dropLast())
        else { return nil }
        switch build {
        case 22000...: return .win11
        case 10240..<22000: return .win10
        case 9600..<10240: return .win81
        case 9200..<9600: return .win8
        case 7600..<9200: return .win7
        case ..<3000: return .winxp
        default: return nil
        }
    }
}

/// A folder waiting to be added to a bottle with "Add Folder".
struct FolderRequest: Identifiable {
    let id = UUID()
    let bottleID: String
    let url: URL
}

struct PinnedProgram: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var path: String
    /// The Mac app made for it in ~/Applications/Winery, if any.
    var macApp: String?
}

struct BottleConfig: Codable, Hashable {
    var name: String
    var windowsVersion: WindowsVersion
    var pinned: [PinnedProgram] = []
    var created = Date()
    /// DirectX 10/11 through Vulkan (DXVK). Optional so older winery.json files still load.
    var dxvk: Bool?
    /// Preset icon and colour (BottleIcon). Optional so older winery.json files still load.
    var icon: String?
    var iconColor: String?
}

/// A bottle is a folder used as a WINEPREFIX (an isolated "Windows"),
/// with a winery.json inside holding its name and pinned programs.
struct Bottle: Identifiable, Hashable {
    let url: URL
    var config: BottleConfig

    var id: String { url.path }
    var driveC: URL { url.appendingPathComponent("drive_c", isDirectory: true) }
    var isInitialized: Bool { FileManager.default.fileExists(atPath: url.appendingPathComponent("system.reg").path) }

    static let configName = "winery.json"
    /// Name used before the app was renamed to Winery.
    static let legacyConfigName = "barrica.json"

    static func load(from dir: URL) -> Bottle? {
        let file = dir.appendingPathComponent(configName)
        let legacy = dir.appendingPathComponent(legacyConfigName)
        if !FileManager.default.fileExists(atPath: file.path), FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.moveItem(at: legacy, to: file)
        }
        guard let data = try? Data(contentsOf: file) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let config = try? decoder.decode(BottleConfig.self, from: data) else { return nil }
        return Bottle(url: dir, config: config)
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(config) {
            try? data.write(to: url.appendingPathComponent(Bottle.configName), options: .atomic)
        }
    }
}

/// Common requirements, installed with Winetricks (it downloads the official installers).
struct Component: Identifiable, Hashable {
    let verb: String
    let name: String
    let detail: String
    var id: String { verb }
}

struct ComponentGroup: Identifiable {
    let title: String
    let items: [Component]
    var id: String { title }
}

enum Catalog {
    static let groups: [ComponentGroup] = [
        ComponentGroup(title: "Visual C++", items: [
            Component(verb: "vcrun2022", name: "Visual C++ 2015–2022", detail: String(localized: "Needed by almost every modern program and game.")),
            Component(verb: "vcrun2013", name: "Visual C++ 2013", detail: String(localized: "Programs from 2013–2015.")),
            Component(verb: "vcrun2010", name: "Visual C++ 2010", detail: String(localized: "Programs from 2010–2013.")),
            Component(verb: "vcrun2008", name: "Visual C++ 2008", detail: String(localized: "Older programs.")),
        ]),
        ComponentGroup(title: ".NET", items: [
            Component(verb: "dotnet48", name: ".NET Framework 4.8", detail: String(localized: "Classic .NET programs. Takes a while to install.")),
            Component(verb: "dotnet40", name: ".NET Framework 4.0", detail: String(localized: "Older .NET programs and XNA.")),
            Component(verb: "dotnetdesktop8", name: ".NET 8 Desktop Runtime", detail: String(localized: "Modern .NET programs (WPF / WinForms).")),
        ]),
        ComponentGroup(title: String(localized: "Graphics and audio"), items: [
            Component(verb: "d3dx9", name: "DirectX 9 (d3dx9)", detail: String(localized: "DirectX 9 libraries many games ask for.")),
            Component(verb: "d3dcompiler_47", name: String(localized: "D3D shader compiler"), detail: String(localized: "For games and programs that compile shaders.")),
            Component(verb: "xact", name: "XACT", detail: String(localized: "DirectX audio for older games.")),
            Component(verb: "openal", name: "OpenAL", detail: String(localized: "3D audio.")),
            Component(verb: "xna40", name: "XNA Framework 4.0", detail: String(localized: "Indie games made with XNA.")),
            Component(verb: "physx", name: "PhysX", detail: String(localized: "NVIDIA physics used by some games.")),
        ]),
        ComponentGroup(title: String(localized: "Other"), items: [
            Component(verb: "corefonts", name: String(localized: "Microsoft fonts"), detail: "Arial, Times New Roman, Verdana…"),
            Component(verb: "gdiplus", name: "GDI+", detail: String(localized: "2D graphics for older programs.")),
        ]),
    ]
}
