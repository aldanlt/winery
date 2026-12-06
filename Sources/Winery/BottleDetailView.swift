import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum DetailTab: String, CaseIterable, Identifiable {
    case programs, requirements, log
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .programs: return "Programs"
        case .requirements: return "Requirements"
        case .log: return "Log"
        }
    }
}

struct BottleDetailView: View {
    @EnvironmentObject var store: BottleStore
    let bottleID: String
    @State private var tab: DetailTab = .programs
    @State private var dropTargeted = false

    var body: some View {
        if let b = store.bottle(bottleID) {
            VStack(spacing: 16) {
                BottleHeader(bottle: b) { store.folderRequest = FolderRequest(bottleID: b.id, url: $0) }

                Picker("Section", selection: $tab) {
                    ForEach(DetailTab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 420)

                Group {
                    switch tab {
                    case .programs: ProgramsTab(bottle: b)
                    case .requirements: RequirementsTab(bottle: b)
                    case .log: LogTab()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentCard(cornerRadius: 22)
            }
            .padding(20)
            .navigationTitle(b.config.name)
            .overlay {
                if dropTargeted {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.winery, style: StrokeStyle(lineWidth: 3, dash: [10]))
                        .background(Color.winery.opacity(0.08), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(
                            Text("Drop to open in “\(b.config.name)”")
                                .font(.title3.bold())
                                .padding(.horizontal, 22).padding(.vertical, 12)
                                .glassCard(cornerRadius: 16)
                        )
                        .padding(10)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                for provider in providers {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated {
                                if url.hasDirectoryPath { store.folderRequest = FolderRequest(bottleID: b.id, url: url) }
                                else { store.open(url, in: b) }
                            }
                        }
                    }
                }
                return true
            }
        }
    }
}

struct BottleHeader: View {
    @EnvironmentObject var store: BottleStore
    let bottle: Bottle
    var addFolder: (URL) -> Void
    @State private var editingName = false
    @State private var newName = ""
    @State private var choosingIcon = false

    private var busy: String? { store.busy[bottle.id] }
    private var ready: Bool { bottle.isInitialized && busy == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Button { choosingIcon = true } label: { BottleIconTile(config: bottle.config, side: 46) }
                    .buttonStyle(.plain)
                    .help("Change Icon")
                    .popover(isPresented: $choosingIcon, arrowEdge: .bottom) { BottleIconPicker(bottle: bottle) }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(bottle.config.name).font(.title.bold())
                        Button { newName = bottle.config.name; editingName = true } label: { Image(systemName: "pencil") }
                            .buttonStyle(.borderless).help("Rename")
                    }
                    Text(bottle.config.dxvk == true
                         ? String(localized: "\(bottle.config.windowsVersion.label) · DirectX 11 via Vulkan")
                         : bottle.config.windowsVersion.label)
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if let busy {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(busy).foregroundStyle(.secondary).lineLimit(1)
                        if store.canCancel(bottle) {
                            Button { store.cancelInstall(bottle) } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.borderless)
                                .help("Stop the install")
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .glassCard(cornerRadius: 12)
                } else if !bottle.isInitialized {
                    Label("Not set up", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    Button("Repair") { Task { await store.initialize(bottle) } }.glassButton()
                } else {
                    Picker("Windows", selection: Binding(
                        get: { bottle.config.windowsVersion },
                        set: { v in Task { await store.setWindowsVersion(bottle, v) } })) {
                        ForEach(WindowsVersion.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Button(role: .destructive) { store.killAll(bottle) } label: { Image(systemName: "stop.fill") }
                        .glassButton()
                        .help("Force-quit every program in this bottle")
                }
            }

            GlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        if let file = chooseFile(startingAt: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first) {
                            store.open(file, in: bottle)
                        }
                    } label: { Label("Open File…", systemImage: "play.fill") }
                        .glassButton(prominent: true)
                        .help("Opens an .exe, .msi, .bat or .lnk in this bottle. You can also drop it here.")
                        .fixedSize()

                    Button {
                        if let folder = chooseFolder() { addFolder(folder) }
                    } label: { Label("Add Folder…", systemImage: "folder.badge.plus") }
                        .glassButton()
                        .help("Installs the requirements of a program folder and pins its main file.")
                        .fixedSize()

                    Menu {
                        Button("Wine Configuration") { store.launch(["winecfg"], in: bottle, title: "winecfg") }
                        Button("Registry Editor") { store.launch(["regedit"], in: bottle, title: "regedit") }
                        Button("Command Prompt") { store.launch(["wineconsole", "cmd"], in: bottle, title: "cmd") }
                        Button("File Explorer") { store.launch(["explorer"], in: bottle, title: "explorer") }
                        Button("Task Manager") { store.launch(["taskmgr"], in: bottle, title: "taskmgr") }
                        Button("Add or Remove Programs") { store.launch(["uninstaller"], in: bottle, title: "uninstaller") }
                        Divider()
                        Toggle("DirectX 11 via Vulkan (DXVK)", isOn: Binding(
                            get: { bottle.config.dxvk == true },
                            set: { on in Task { await store.setDXVK(on, in: bottle) } }))
                            .disabled(!DXVK.isAvailable || store.busy[bottle.id] != nil)
                    } label: { Label("Tools", systemImage: "wrench.and.screwdriver") }
                        .glassButton()
                        .fixedSize()

                    Button { NSWorkspace.shared.open(bottle.driveC) } label: { Label("Drive C:", systemImage: "internaldrive") }
                        .glassButton()
                        .fixedSize()

                    Spacer(minLength: 0)
                }
            }
            .disabled(!ready)
        }
        .padding(18)
        .glassCard(cornerRadius: 24)
        .alert("Rename", isPresented: $editingName) {
            TextField("Name", text: $newName)
            Button("Save") {
                let n = newName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { store.rename(bottle, to: n) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

// MARK: - Programs

struct ProgramsTab: View {
    @EnvironmentObject var store: BottleStore
    let bottle: Bottle
    @State private var shortcuts: [URL] = []
    @State private var renaming: PinnedProgram?
    @State private var newName = ""
    @State private var nameTaken = false

    private let columns = [GridItem(.adaptive(minimum: 112, maximum: 140), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Apps").font(.headline)
                    Spacer()
                    Button("Pin Program…") {
                        if let file = chooseFile(startingAt: bottle.driveC, prompt: String(localized: "Pin")) {
                            store.pin(file, in: bottle)
                        }
                    }
                    .buttonStyle(.borderless)
                }
                if bottle.config.pinned.isEmpty {
                    Text("Use “Add Folder…” with a program's folder: Winery installs it with what it needs and puts it here, ready to open with one click.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                        ForEach(bottle.config.pinned) { p in
                            let exe = URL(fileURLWithPath: p.path)
                            ProgramTile(name: p.name, exe: exe, missing: !FileManager.default.fileExists(atPath: p.path),
                                        hasMacApp: p.macApp != nil) {
                                store.open(exe, in: bottle)
                            }
                            .contextMenu {
                                Button("Open") { store.open(exe, in: bottle) }
                                Button("Rename…") { newName = p.name; renaming = p }
                                if p.macApp != nil {
                                    Button("Show Mac App in Finder") {
                                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p.macApp!)])
                                    }
                                    Button("Remove Mac App") { store.removeMacApp(for: p, in: bottle) }
                                } else {
                                    Button("Make Mac App") { store.createMacApp(for: p, in: bottle) }
                                }
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([exe]) }
                                Divider()
                                Button("Unpin", role: .destructive) { store.unpin(p, in: bottle) }
                            }
                        }
                    }
                }

                HStack {
                    Text("Installed (Start Menu)").font(.headline)
                    Spacer()
                    Button { shortcuts = store.startMenuShortcuts(bottle) } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless).help("Refresh")
                }
                .padding(.top, 6)
                if shortcuts.isEmpty {
                    Text("Programs you install in this bottle show up here.").foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                        ForEach(shortcuts, id: \.self) { lnk in
                            ProgramTile(name: lnk.deletingPathExtension().lastPathComponent, exe: nil, missing: false, hasMacApp: false) {
                                store.launch(["start", "/unix", lnk.path], in: bottle, title: lnk.lastPathComponent)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .onAppear { shortcuts = store.startMenuShortcuts(bottle) }
        .onChange(of: store.busy[bottle.id]) { _, _ in shortcuts = store.startMenuShortcuts(bottle) }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") {
                if let p = renaming, !store.renameProgram(p, to: newName, in: bottle),
                   !newName.trimmingCharacters(in: .whitespaces).isEmpty {
                    nameTaken = true
                }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: {
            Text("Its Mac app is renamed too.")
        }
        .alert("That name is already used", isPresented: $nameTaken) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Another app in this bottle is called “\(newName.trimmingCharacters(in: .whitespaces))”. Choose a different name.")
        }
    }
}

/// One app in the bottle: its icon and name; a click opens it.
struct ProgramTile: View {
    let name: String
    let exe: URL?
    let missing: Bool
    let hasMacApp: Bool
    let action: () -> Void
    @State private var icon: NSImage?
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if let icon {
                            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
                        } else {
                            Image(systemName: "app.dashed").resizable().scaledToFit().padding(8).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 56, height: 56)
                    .opacity(missing ? 0.35 : 1)
                    if hasMacApp {
                        Image(systemName: "macwindow").font(.caption2).padding(3)
                            .background(.thinMaterial, in: Circle())
                            .help("Also a Mac app")
                    }
                }
                Text(missing ? String(localized: "\(name) (missing)") : name)
                    .font(.callout).lineLimit(2).multilineTextAlignment(.center)
                    .foregroundStyle(missing ? .red : .primary)
            }
            .frame(maxWidth: .infinity, minHeight: 104)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(hovering ? 0.12 : 0.05)))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(missing)
        .onHover { hovering = $0 }
        .help(exe?.path ?? name)
        .task(id: exe) {
            guard let exe else { return }
            icon = await Task.detached { ProgramIcon.image(for: exe) }.value
        }
    }
}

// MARK: - Requirements

struct RequirementsTab: View {
    @EnvironmentObject var store: BottleStore
    let bottle: Bottle
    @State private var installed: Set<String> = []
    @State private var loading = false
    @State private var customVerb = ""

    private var busy: Bool { store.busy[bottle.id] != nil }

    var body: some View {
        if store.wine?.winetricks == nil {
            VStack(spacing: 12) {
                Image(systemName: "shippingbox").font(.system(size: 40, weight: .light)).foregroundStyle(.secondary)
                Text("Winetricks is missing").font(.title3.bold())
                Text("Install it with Homebrew: brew install winetricks").foregroundStyle(.secondary)
                Button("Search Again") { store.redetectWine() }.glassButton()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                Section {
                    HStack(alignment: .top) {
                        Text("Winetricks downloads each component from its official source (Microsoft, etc.) and installs it only in this bottle. Install only what the program needs.")
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        if loading { ProgressView().controlSize(.small) }
                        Button { Task { await refresh() } } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(.borderless).help("Check what is installed")
                    }
                }
                ForEach(Catalog.groups) { group in
                    Section(group.title) {
                        ForEach(group.items) { c in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(c.name)
                                        Text(c.verb).font(.caption.monospaced()).foregroundStyle(.tertiary)
                                    }
                                    Text(c.detail).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if installed.contains(c.verb) {
                                    Label("Installed", systemImage: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                } else {
                                    Button("Install") { install(c.verb) }
                                        .glassButton()
                                        .disabled(busy || !bottle.isInitialized)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                Section("Other component") {
                    HStack {
                        TextField("Winetricks name (e.g. vcrun2019, dxvk, mfc140)", text: $customVerb)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(installCustom)
                        Button("Install", action: installCustom)
                            .glassButton()
                            .disabled(busy || customVerb.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .task(id: "\(bottle.isInitialized)-\(store.busy[bottle.id] == nil)") {
                if store.busy[bottle.id] == nil { await refresh() }
            }
        }
    }

    private func refresh() async {
        loading = true
        installed = await store.installedComponents(bottle)
        loading = false
    }

    private func install(_ verb: String) {
        Task { await store.install(verb, in: bottle) }
    }

    private func installCustom() {
        let verb = customVerb.trimmingCharacters(in: .whitespaces).lowercased()
        guard verb.range(of: #"^[a-z0-9_\-=.]+$"#, options: .regularExpression) != nil else {
            store.logLine("✖︎ " + String(localized: "“\(customVerb)” does not look like a valid Winetricks name."))
            return
        }
        customVerb = ""
        install(verb)
    }
}

// MARK: - Log

struct LogTab: View {
    @EnvironmentObject var store: BottleStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Toggle("Detailed Wine log", isOn: $store.verbose)
                    .help("Shows Wine's internal messages. Useful when a program does not start.")
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.log, forType: .string)
                }
                .glassButton()
                Button("Clear") { store.log = "" }.glassButton()
            }
            ScrollViewReader { proxy in
                ScrollView {
                    Text(store.log.isEmpty ? String(localized: "What Wine and Winetricks do shows up here.") : store.log)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(store.log.isEmpty ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                    Color.clear.frame(height: 1).id("end")
                }
                .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: store.log) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
                .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
        .padding(16)
    }
}

// MARK: - Add folder

struct AddFolderView: View {
    @EnvironmentObject var store: BottleStore
    @Environment(\.dismiss) private var dismiss
    let bottle: Bottle
    let folder: URL

    @State private var analysis: FolderAnalysis?
    @State private var installed: Set<String> = []
    @State private var main: URL?
    @State private var selected: Set<String> = []
    @State private var copyIntoBottle = true
    @State private var useBundled = true
    @State private var makeMacApp = true
    @State private var appName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill").font(.system(size: 30)).foregroundStyle(Color.winery.gradient)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add Folder to “\(bottle.config.name)”").font(.title2.bold())
                    Text(folder.path).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }

            if let analysis {
                Form {
                    Section("Main file") {
                        TextField("App name", text: $appName)
                        if store.isProgramNameTaken(appName, in: bottle, excluding: existingProgram?.id) {
                            Text("Another app in this bottle has this name: it will be saved as “\(store.uniqueProgramName(appName, in: bottle))”.")
                                .font(.caption).foregroundStyle(.orange)
                        }
                        if let existing = existingProgram {
                            Text("This program is already in the bottle as “\(existing.name)”: Winery reuses it and only installs what is missing.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if analysis.candidates.isEmpty {
                            Text("No Windows executable was found in this folder.").foregroundStyle(.secondary)
                        } else {
                            Picker("Opens with", selection: $main) {
                                ForEach(analysis.candidates, id: \.self) { Text(analysis.relativePath($0)).tag(Optional($0)) }
                                Text("None").tag(URL?.none)
                            }
                        }
                    }
                    Section {
                        if analysis.requirements.isEmpty {
                            Text("No requirements were detected.").foregroundStyle(.secondary)
                        }
                        ForEach(analysis.requirements) { r in
                            Toggle(isOn: Binding(
                                get: { installed.contains(r.verb) || selected.contains(r.verb) },
                                set: { if $0 { selected.insert(r.verb) } else { selected.remove(r.verb) } })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(r.name)
                                        Text(r.verb).font(.caption.monospaced()).foregroundStyle(.tertiary)
                                        if installed.contains(r.verb) {
                                            Text("Already installed").font(.caption).foregroundStyle(.green)
                                        } else if !r.recommended {
                                            Text("Optional").font(.caption).foregroundStyle(.orange)
                                        }
                                    }
                                    Text(r.reasons.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    if useBundled && !r.installers.isEmpty && !installed.contains(r.verb) {
                                        Label("Uses the folder's installer", systemImage: "shippingbox")
                                            .font(.caption).foregroundStyle(Color.winery)
                                    }
                                    if !r.recommended && !installed.contains(r.verb) {
                                        Text("Only its installer is included. Most programs do not need it, and it takes a long time to install.")
                                            .font(.caption).foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            .disabled(installed.contains(r.verb))
                        }
                    } header: {
                        Text("Requirements")
                    } footer: {
                        if analysis.requirements.contains(where: { !$0.installers.isEmpty }) {
                            Toggle("Use the installers included in the folder", isOn: $useBundled)
                                .toggleStyle(.checkbox).font(.caption)
                            Text(useBundled
                                 ? "Copies identical to Microsoft's are installed without downloading anything; Visual C++, DirectX and OpenAL ones are installed directly. Anything else is downloaded with Winetricks."
                                 : "Every requirement is downloaded and installed with Winetricks.")
                        } else {
                            Text("Requirements are downloaded and installed with Winetricks.")
                        }
                    }
                    Section {
                        Toggle("Install the program in the bottle (C:\\Games)", isOn: $copyIntoBottle)
                        Toggle("Make a Mac app for it (Launchpad, Dock, Spotlight)", isOn: $makeMacApp)
                            .disabled(main == nil)
                    } footer: {
                        Text("The program shows up in the bottle's Programs, ready to open with one click.")
                    }
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
            } else {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Analyzing the folder…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .glassButton()
                Button("Get Ready") { prepare() }
                    .keyboardShortcut(.defaultAction)
                    .glassButton(prominent: true)
                    .disabled(analysis == nil || !bottle.isInitialized || store.busy[bottle.id] != nil)
            }
        }
        .padding(22)
        .frame(width: 600, height: 600)
        .task {
            let target = folder
            let result = await Task.detached { FolderAnalyzer.analyze(target) }.value
            main = result.main
            appName = folder.lastPathComponent
            selected = Set(result.requirements.filter(\.recommended).map(\.verb))
            analysis = result
            if let existing = existingProgram { appName = existing.name }
            installed = await store.installedComponents(bottle)
            selected.subtract(installed)
        }
    }

    /// The app this folder already became in the bottle, if it was added before.
    private var existingProgram: PinnedProgram? {
        guard let main, let analysis else { return nil }
        let rel = analysis.relativePath(main)
        let candidates = [main.path,
                          bottle.driveC.appendingPathComponent("Games/\(folder.lastPathComponent)/\(rel)").path]
        let current = store.bottle(bottle.id) ?? bottle
        return current.config.pinned.first { candidates.contains($0.path) }
    }

    private func prepare() {
        guard let analysis else { return }
        let verbs = analysis.requirements.map(\.verb).filter { selected.contains($0) && !installed.contains($0) }
        let chosenMain = main
        let copy = copyIntoBottle
        let macApp = makeMacApp && main != nil
        var bundled: [String: [URL]] = [:]
        if useBundled {
            for r in analysis.requirements where verbs.contains(r.verb) && !r.installers.isEmpty { bundled[r.verb] = r.installers }
        }
        let installers = bundled
        let existing = existingProgram
        let name = appName
        let target = bottle
        Task {
            await store.prepareFolder(folder, main: chosenMain, verbs: verbs, bundled: installers,
                                      copyIntoBottle: copy, macApp: macApp, name: existing?.name ?? name, in: target)
            // Added again with a new name: rename the existing app (and its Mac app).
            if let existing, existing.name != name.trimmingCharacters(in: .whitespacesAndNewlines),
               let current = store.bottle(target.id)?.config.pinned.first(where: { $0.id == existing.id }) {
                store.renameProgram(current, to: name, in: target)
            }
        }
        dismiss()
    }
}
