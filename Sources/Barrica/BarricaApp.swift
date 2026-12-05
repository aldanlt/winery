import AppKit
import SwiftUI

@main
struct BarricaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = BottleStore.shared

    init() {
        // `Barrica --analyze <folder>` prints what "Add Folder" would detect, without opening the UI.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--analyze"), i + 1 < args.count {
            let analysis = FolderAnalyzer.analyze(URL(fileURLWithPath: args[i + 1]))
            print("Main executable candidates:")
            for c in analysis.candidates { print("  \(analysis.relativePath(c))") }
            if let main = analysis.main, let pe = PEFile.parse(main) {
                print("Imports of \(main.lastPathComponent): \(pe.imports.joined(separator: ", "))")
            }
            print("Requirements:")
            for r in analysis.requirements { print("  \(r.verb) — \(r.reasons.joined(separator: "; "))") }
            exit(0)
        }
    }

    var body: some Scene {
        Window("Barrica", id: "main") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 900, minHeight: 600)
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Files opened with "Open With → Barrica" or dropped on the Dock icon.
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in BottleStore.shared.handleOpened(urls) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
func chooseFile(startingAt directory: URL? = nil, prompt: String? = nil) -> URL? {
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.directoryURL = directory
    panel.prompt = prompt ?? String(localized: "Open")
    return panel.runModal() == .OK ? panel.url : nil
}

@MainActor
func chooseFolder() -> URL? {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    panel.prompt = String(localized: "Add")
    panel.message = String(localized: "Choose the folder of a Windows program or game.")
    return panel.runModal() == .OK ? panel.url : nil
}
