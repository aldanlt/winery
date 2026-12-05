import AppKit
import SwiftUI

@main
struct BarricaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = BottleStore.shared

    var body: some Scene {
        Window("Barrica", id: "main") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 860, minHeight: 560)
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Archivos abiertos con "Abrir con → Barrica" o arrastrados al icono del Dock.
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in BottleStore.shared.pendingOpen.append(contentsOf: urls) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
func chooseFile(startingAt directory: URL? = nil, prompt: String = "Abrir") -> URL? {
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.directoryURL = directory
    panel.prompt = prompt
    return panel.runModal() == .OK ? panel.url : nil
}
