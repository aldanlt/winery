import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: BottleStore
    @State private var selection: String?
    @State private var showCreate = false
    @State private var toDelete: Bottle?
    /// Bottles whose apps are unfolded in the sidebar (paths, one per line), kept between launches.
    @AppStorage("expandedBottles") private var expandedStore = ""

    private var expanded: Set<String> { Set(expandedStore.split(separator: "\n").map(String.init)) }
    private func toggle(_ b: Bottle) {
        var set = expanded
        if set.contains(b.id) { set.remove(b.id) } else { set.insert(b.id) }
        withAnimation(.snappy(duration: 0.2)) { expandedStore = set.sorted().joined(separator: "\n") }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Bottles") {
                    ForEach(store.bottles) { b in
                        HStack(spacing: 10) {
                            BottleIconTile(config: b.config)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(b.config.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                Text(b.config.pinned.isEmpty ? b.config.windowsVersion.label
                                     : b.config.pinned.count == 1
                                     ? String(localized: "\(b.config.windowsVersion.label) · 1 app")
                                     : String(localized: "\(b.config.windowsVersion.label) · \(b.config.pinned.count) apps"))
                                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if store.busy[b.id] != nil { ProgressView().controlSize(.small) }
                            if !b.config.pinned.isEmpty {
                                Button { toggle(b) } label: {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        .rotationEffect(.degrees(expanded.contains(b.id) ? 90 : 0))
                                        .frame(width: 22, height: 22)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(expanded.contains(b.id) ? "Hide Apps" : "Show Apps")
                            }
                        }
                        .padding(.vertical, 5)
                        .tag(b.id)
                        .contextMenu {
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([b.url]) }
                            Divider()
                            Button("Delete…", role: .destructive) { toDelete = b }
                        }

                        // The bottle's apps, as shortcuts that open them (not selectable rows).
                        if expanded.contains(b.id) {
                            ForEach(b.config.pinned) { p in
                                SidebarAppRow(program: p) { store.open(URL(fileURLWithPath: p.path), in: b) }
                            }
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
            .toolbar {
                ToolbarItem {
                    Button { showCreate = true } label: { Label("New Bottle", systemImage: "plus") }
                        .help("New Bottle")
                        .disabled(store.wine == nil)
                }
            }
        } detail: {
            ZStack {
                WineryBackdrop()
                if store.wine == nil {
                    WineMissingView()
                } else if let id = selection, store.bottle(id) != nil {
                    BottleDetailView(bottleID: id).id(id)
                } else {
                    EmptyStateView { showCreate = true }
                }
            }
        }
        .sheet(isPresented: $showCreate) {
            CreateBottleView { selection = $0 }.environmentObject(store)
        }
        .sheet(isPresented: Binding(get: { !store.pendingOpen.isEmpty },
                                    set: { if !$0 { store.pendingOpen.removeAll() } })) {
            OpenWithBottleView(preselected: selection).environmentObject(store)
        }
        .sheet(item: $store.folderRequest) { request in
            if let b = store.bottle(request.bottleID) {
                AddFolderView(bottle: b, folder: request.url).environmentObject(store)
            }
        }
        .onChange(of: store.folderRequest?.bottleID) { _, id in if let id { selection = id } }
        .confirmationDialog("Delete the bottle “\(toDelete?.config.name ?? "")”?",
                            isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) {
                if let b = toDelete {
                    if selection == b.id { selection = nil }
                    Task { await store.delete(b) }
                }
                toDelete = nil
            }
        } message: {
            Text("Programs installed inside it are deleted too. You can restore it from the Trash until you empty it.")
        }
        .onAppear { if selection == nil { selection = store.bottles.first?.id } }
    }
}

struct EmptyStateView: View {
    var create: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "wineglass")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(Color.winery.gradient)
            Text("No bottle selected").font(.title2.bold())
            Text("A bottle is an isolated Windows where you install programs and their requirements.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 340)
            Button("Create Bottle", action: create)
                .glassButton(prominent: true)
                .controlSize(.large)
        }
        .padding(36)
        .glassCard(cornerRadius: 28)
    }
}

struct WineMissingView: View {
    @EnvironmentObject var store: BottleStore

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.orange)
            Text("Wine was not found").font(.title2.bold())
            Text("Winery uses the official WineHQ build installed in /Applications (Wine Stable, Staging or Devel).")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 360)
            Button("Search Again") { store.redetectWine() }.glassButton()
        }
        .padding(36)
        .glassCard(cornerRadius: 28)
    }
}

struct CreateBottleView: View {
    @EnvironmentObject var store: BottleStore
    @Environment(\.dismiss) private var dismiss
    var onCreated: (String) -> Void
    @State private var name = ""
    @State private var version: WindowsVersion = .win10
    @State private var dxvk = DXVK.isAvailable

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New Bottle").font(.title2.bold())
            Form {
                TextField("Name", text: $name, prompt: Text("For example: Games"))
                Picker("Windows version", selection: $version) {
                    ForEach(WindowsVersion.allCases) { Text($0.label).tag($0) }
                }
                Toggle(isOn: $dxvk) {
                    Text("DirectX 11 via Vulkan (DXVK)")
                    Text("Needed by most recent games. Uses Metal through MoltenVK.")
                }
                .disabled(!DXVK.isAvailable)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            Text("It is stored in ~/Library/Application Support/Winery/Bottles. The first setup takes a few seconds.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .glassButton()
                Button("Create") {
                    let b = store.create(name: name.trimmingCharacters(in: .whitespaces), version: version, dxvk: dxvk)
                    onCreated(b.id)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .glassButton(prominent: true)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 460)
    }
}

/// Pick a bottle for files opened from Finder.
struct OpenWithBottleView: View {
    @EnvironmentObject var store: BottleStore
    @Environment(\.dismiss) private var dismiss
    var preselected: String?
    @State private var choice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Which bottle should open it?").font(.title2.bold())
            ForEach(store.pendingOpen, id: \.self) { url in
                Label(url.lastPathComponent, systemImage: url.hasDirectoryPath ? "folder" : "doc").foregroundStyle(.secondary)
            }
            if store.bottles.isEmpty {
                Text("You have no bottles yet. Create one first with the + button.")
            } else {
                Picker("Bottle", selection: $choice) {
                    ForEach(store.bottles) { Text($0.config.name).tag(Optional($0.id)) }
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { store.pendingOpen.removeAll(); dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .glassButton()
                Button("Open") {
                    let urls = store.pendingOpen
                    store.pendingOpen.removeAll()
                    dismiss()
                    if let id = choice, let b = store.bottle(id) {
                        // Let this sheet close before "Add Folder" opens.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.route(urls, to: b) }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .glassButton(prominent: true)
                .disabled(choice == nil)
            }
        }
        .padding(22)
        .frame(width: 440)
        .onAppear { choice = preselected ?? store.bottles.first?.id }
    }
}

/// A pinned program under its bottle in the sidebar: its icon and name; a click opens it.
struct SidebarAppRow: View {
    let program: PinnedProgram
    let open: () -> Void
    @State private var icon: NSImage?
    @State private var hovering = false

    private var exe: URL { URL(fileURLWithPath: program.path) }
    private var missing: Bool { !FileManager.default.fileExists(atPath: program.path) }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Group {
                    if let icon { Image(nsImage: icon).resizable().interpolation(.high).scaledToFit() }
                    else { Image(systemName: "app.dashed").resizable().scaledToFit().foregroundStyle(.secondary) }
                }
                .frame(width: 18, height: 18)
                Text(program.name).font(.system(size: 12.5)).lineLimit(1)
                    .foregroundStyle(missing ? .secondary : .primary)
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(.secondary)
                    .opacity(hovering && !missing ? 1 : 0)
            }
            .padding(.leading, 40)
            .padding(.vertical, 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(missing)
        .onHover { hovering = $0 }
        .help(missing ? String(localized: "\(program.name) (missing)") : String(localized: "Open \(program.name)"))
        .task(id: program.path) {
            let exe = exe
            icon = await Task.detached { ProgramIcon.image(for: exe) }.value
        }
    }
}
