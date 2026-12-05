import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: BottleStore
    @State private var selection: String?
    @State private var showCreate = false
    @State private var toDelete: Bottle?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Botellas") {
                    ForEach(store.bottles) { b in
                        HStack {
                            Label(b.config.name, systemImage: "shippingbox")
                            Spacer()
                            if store.busy[b.id] != nil { ProgressView().controlSize(.small) }
                        }
                        .tag(b.id)
                        .contextMenu {
                            Button("Mostrar en el Finder") { NSWorkspace.shared.activateFileViewerSelecting([b.url]) }
                            Divider()
                            Button("Eliminar…", role: .destructive) { toDelete = b }
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            .toolbar {
                ToolbarItem {
                    Button { showCreate = true } label: { Label("Nueva botella", systemImage: "plus") }
                        .help("Nueva botella")
                        .disabled(store.wine == nil)
                }
            }
        } detail: {
            if store.wine == nil {
                WineMissingView()
            } else if let id = selection, store.bottle(id) != nil {
                BottleDetailView(bottleID: id).id(id)
            } else {
                ContentUnavailableView {
                    Label("Ninguna botella seleccionada", systemImage: "shippingbox")
                } description: {
                    Text("Una botella es un Windows aislado donde instalas programas y sus requisitos.")
                } actions: {
                    Button("Crear botella") { showCreate = true }.buttonStyle(.borderedProminent)
                }
            }
        }
        .sheet(isPresented: $showCreate) {
            CreateBottleView { selection = $0 }
        }
        .sheet(isPresented: Binding(get: { !store.pendingOpen.isEmpty },
                                    set: { if !$0 { store.pendingOpen.removeAll() } })) {
            OpenWithBottleView(preselected: selection)
        }
        .confirmationDialog("¿Eliminar la botella «\(toDelete?.config.name ?? "")»?",
                            isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Mover a la Papelera", role: .destructive) {
                if let b = toDelete {
                    if selection == b.id { selection = nil }
                    Task { await store.delete(b) }
                }
                toDelete = nil
            }
        } message: {
            Text("Se borran también los programas instalados dentro. Podrás recuperarla de la Papelera mientras no la vacíes.")
        }
        .onAppear { if selection == nil { selection = store.bottles.first?.id } }
    }
}

struct WineMissingView: View {
    @EnvironmentObject var store: BottleStore
    var body: some View {
        ContentUnavailableView {
            Label("No se encuentra Wine", systemImage: "exclamationmark.triangle")
        } description: {
            Text("Barrica usa el Wine oficial de WineHQ instalado en /Applications (Wine Stable, Staging o Devel).")
        } actions: {
            Button("Volver a buscar") { store.redetectWine() }
        }
    }
}

struct CreateBottleView: View {
    @EnvironmentObject var store: BottleStore
    @Environment(\.dismiss) private var dismiss
    var onCreated: (String) -> Void
    @State private var name = ""
    @State private var version: WindowsVersion = .win10

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Nueva botella").font(.title2.bold())
            Form {
                TextField("Nombre", text: $name, prompt: Text("Por ejemplo: Juegos"))
                Picker("Versión de Windows", selection: $version) {
                    ForEach(WindowsVersion.allCases) { Text($0.label).tag($0) }
                }
            }
            .formStyle(.grouped)
            Text("Se crea en ~/Library/Application Support/Barrica/Bottles. Tarda unos segundos la primera vez.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Crear") {
                    let b = store.create(name: name.trimmingCharacters(in: .whitespaces), version: version)
                    onCreated(b.id)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

/// Elegir botella para archivos abiertos desde el Finder.
struct OpenWithBottleView: View {
    @EnvironmentObject var store: BottleStore
    @Environment(\.dismiss) private var dismiss
    var preselected: String?
    @State private var choice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("¿En qué botella lo abro?").font(.title2.bold())
            ForEach(store.pendingOpen, id: \.self) { url in
                Label(url.lastPathComponent, systemImage: "doc").foregroundStyle(.secondary)
            }
            if store.bottles.isEmpty {
                Text("Todavía no tienes botellas. Crea una primero con el botón +.")
            } else {
                Picker("Botella", selection: $choice) {
                    ForEach(store.bottles) { Text($0.config.name).tag(Optional($0.id)) }
                }
            }
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { store.pendingOpen.removeAll(); dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Abrir") {
                    if let id = choice, let b = store.bottle(id) {
                        for url in store.pendingOpen { store.open(url, in: b) }
                    }
                    store.pendingOpen.removeAll()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(choice == nil)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear { choice = preselected ?? store.bottles.first?.id }
    }
}
