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
}

struct PinnedProgram: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var path: String
}

struct BottleConfig: Codable, Hashable {
    var name: String
    var windowsVersion: WindowsVersion
    var pinned: [PinnedProgram] = []
    var created = Date()
}

/// Una botella es una carpeta que hace de WINEPREFIX (un "Windows" aislado),
/// con un barrica.json dentro para el nombre y los programas fijados.
struct Bottle: Identifiable, Hashable {
    let url: URL
    var config: BottleConfig

    var id: String { url.path }
    var driveC: URL { url.appendingPathComponent("drive_c", isDirectory: true) }
    var isInitialized: Bool { FileManager.default.fileExists(atPath: url.appendingPathComponent("system.reg").path) }

    static let configName = "barrica.json"

    static func load(from dir: URL) -> Bottle? {
        let file = dir.appendingPathComponent(configName)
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

/// Requisitos habituales, instalables con Winetricks (descarga los instaladores oficiales).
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
            Component(verb: "vcrun2022", name: "Visual C++ 2015–2022", detail: "La que piden casi todos los programas y juegos actuales."),
            Component(verb: "vcrun2013", name: "Visual C++ 2013", detail: "Programas de 2013–2015."),
            Component(verb: "vcrun2010", name: "Visual C++ 2010", detail: "Programas de 2010–2013."),
            Component(verb: "vcrun2008", name: "Visual C++ 2008", detail: "Programas antiguos."),
        ]),
        ComponentGroup(title: ".NET", items: [
            Component(verb: "dotnet48", name: ".NET Framework 4.8", detail: "Programas .NET clásicos. Tarda bastante en instalarse."),
            Component(verb: "dotnet40", name: ".NET Framework 4.0", detail: "Programas .NET antiguos y XNA."),
            Component(verb: "dotnetdesktop8", name: ".NET 8 Desktop Runtime", detail: "Programas .NET modernos (WPF / WinForms)."),
        ]),
        ComponentGroup(title: "Gráficos y audio", items: [
            Component(verb: "d3dx9", name: "DirectX 9 (d3dx9)", detail: "Bibliotecas de DirectX 9 que piden muchos juegos."),
            Component(verb: "d3dcompiler_47", name: "Compilador de shaders D3D", detail: "Para juegos y programas que compilan shaders."),
            Component(verb: "xact", name: "XACT", detail: "Audio de DirectX para juegos antiguos."),
            Component(verb: "openal", name: "OpenAL", detail: "Audio 3D."),
            Component(verb: "xna40", name: "XNA Framework 4.0", detail: "Juegos indie hechos con XNA."),
            Component(verb: "physx", name: "PhysX", detail: "Física de NVIDIA para algunos juegos."),
        ]),
        ComponentGroup(title: "Otros", items: [
            Component(verb: "corefonts", name: "Fuentes de Microsoft", detail: "Arial, Times New Roman, Verdana…"),
            Component(verb: "gdiplus", name: "GDI+", detail: "Gráficos 2D para programas antiguos."),
        ]),
    ]
}
