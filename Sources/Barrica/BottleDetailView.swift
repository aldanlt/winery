import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct BottleDetailView: View {
    @EnvironmentObject var store: BottleStore
    let bottleID: String
    @State private var dropTargeted = false

    var body: some View {
        if let b = store.bottle(bottleID) {
            VStack(alignment: .leading, spacing: 0) {
                BottleHeader(bottle: b)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                Divider()
                TabView {
                    ProgramsTab(bottle: b).tabItem { Text("Programas") }
                    RequirementsTab(bottle: b).tabItem { Text("Requisitos") }
                    LogTab().tabItem { Text("Registro") }
                }
                .padding(16)
            }
            .navigationTitle(b.config.name)
            .overlay {
                if dropTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                        .background(Color.accentColor.opacity(0.06))
                        .overlay(Text("Suelta para abrir en «\(b.config.name)»").font(.title3.bold()))
                        .padding(8)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                for provider in providers {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        DispatchQueue.main.async { MainActor.assumeIsolated { store.open(url, in: b) } }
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
    @State private var editingName = false
    @State private var newName = ""

    private var busy: String? { store.busy[bottle.id] }
    private var ready: Bool { bottle.isInitialized && busy == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(bottle.config.name).font(.largeTitle.bold())
                Button { newName = bottle.config.name; editingName = true } label: { Image(systemName: "pencil") }
                    .buttonStyle(.borderless).help("Cambiar nombre")
                Spacer()
                if let busy {
                    ProgressView().controlSize(.small)
                    Text(busy).foregroundStyle(.secondary)
                } else if !bottle.isInitialized {
                    Label("Sin inicializar", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    Button("Reparar") { Task { await store.initialize(bottle) } }
                }
            }
            HStack(spacing: 10) {
                Button {
                    if let file = chooseFile(startingAt: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first) {
                        store.open(file, in: bottle)
                    }
                } label: { Label("Abrir archivo…", systemImage: "play.fill") }
                    .buttonStyle(.borderedProminent)
                    .help("Abre un .exe, .msi, .bat o .lnk en esta botella. También puedes arrastrarlo aquí.")

                Menu {
                    Button("Configuración de Wine") { store.launch(["winecfg"], in: bottle, title: "winecfg") }
                    Button("Editor del registro") { store.launch(["regedit"], in: bottle, title: "regedit") }
                    Button("Consola (cmd)") { store.launch(["wineconsole", "cmd"], in: bottle, title: "cmd") }
                    Button("Explorador de archivos") { store.launch(["explorer"], in: bottle, title: "explorer") }
                    Button("Administrador de tareas") { store.launch(["taskmgr"], in: bottle, title: "taskmgr") }
                    Button("Agregar o quitar programas") { store.launch(["uninstaller"], in: bottle, title: "uninstaller") }
                } label: { Label("Herramientas", systemImage: "wrench.and.screwdriver") }
                    .fixedSize()

                Button { NSWorkspace.shared.open(bottle.driveC) } label: { Label("Disco C:", systemImage: "internaldrive") }

                Spacer()

                Picker("Windows", selection: Binding(
                    get: { bottle.config.windowsVersion },
                    set: { v in Task { await store.setWindowsVersion(bottle, v) } })) {
                    ForEach(WindowsVersion.allCases) { Text($0.label).tag($0) }
                }
                .fixedSize()

                Button(role: .destructive) { store.killAll(bottle) } label: { Label("Cerrar todo", systemImage: "stop.fill") }
                    .help("Cierra a la fuerza todos los programas de esta botella")
            }
            .disabled(!ready)
        }
        .alert("Cambiar nombre", isPresented: $editingName) {
            TextField("Nombre", text: $newName)
            Button("Guardar") {
                let n = newName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { store.rename(bottle, to: n) }
            }
            Button("Cancelar", role: .cancel) {}
        }
    }
}

// MARK: - Programas

struct ProgramsTab: View {
    @EnvironmentObject var store: BottleStore
    let bottle: Bottle
    @State private var shortcuts: [URL] = []

    var body: some View {
        List {
            Section {
                if bottle.config.pinned.isEmpty {
                    Text("Fija los programas que uses a menudo para abrirlos con un clic.")
                        .foregroundStyle(.secondary)
                }
                ForEach(bottle.config.pinned) { p in
                    ProgramRow(name: p.name, detail: p.path,
                               missing: !FileManager.default.fileExists(atPath: p.path)) {
                        store.open(URL(fileURLWithPath: p.path), in: bottle)
                    }
                    .contextMenu {
                        Button("Mostrar en el Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p.path)])
                        }
                        Button("Quitar de fijados", role: .destructive) { store.unpin(p, in: bottle) }
                    }
                }
            } header: {
                HStack {
                    Text("Fijados")
                    Spacer()
                    Button("Fijar programa…") {
                        if let file = chooseFile(startingAt: bottle.driveC, prompt: "Fijar") {
                            store.pin(file, in: bottle)
                        }
                    }
                    .buttonStyle(.borderless)
                }
            }

            Section {
                if shortcuts.isEmpty {
                    Text("Aquí aparecen los programas que instales en esta botella.").foregroundStyle(.secondary)
                }
                ForEach(shortcuts, id: \.self) { lnk in
                    ProgramRow(name: lnk.deletingPathExtension().lastPathComponent,
                               detail: lnk.deletingLastPathComponent().lastPathComponent, missing: false) {
                        store.launch(["start", "/unix", lnk.path], in: bottle, title: lnk.lastPathComponent)
                    }
                }
            } header: {
                HStack {
                    Text("Instalados (menú Inicio)")
                    Spacer()
                    Button { shortcuts = store.startMenuShortcuts(bottle) } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless).help("Actualizar")
                }
            }
        }
        .onAppear { shortcuts = store.startMenuShortcuts(bottle) }
        .onChange(of: store.busy[bottle.id]) { _, _ in shortcuts = store.startMenuShortcuts(bottle) }
    }
}

struct ProgramRow: View {
    let name: String
    let detail: String
    let missing: Bool
    let action: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "app.dashed").font(.title2).foregroundStyle(.secondary)
            VStack(alignment: .leading) {
                Text(name)
                Text(missing ? "No se encuentra el archivo" : detail)
                    .font(.caption).foregroundStyle(missing ? .red : .secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button(action: action) { Image(systemName: "play.fill") }
                .disabled(missing)
                .help("Abrir")
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Requisitos

struct RequirementsTab: View {
    @EnvironmentObject var store: BottleStore
    let bottle: Bottle
    @State private var installed: Set<String> = []
    @State private var loading = false
    @State private var customVerb = ""

    private var busy: Bool { store.busy[bottle.id] != nil }

    var body: some View {
        if store.wine?.winetricks == nil {
            ContentUnavailableView {
                Label("Falta Winetricks", systemImage: "shippingbox")
            } description: {
                Text("Instálalo con Homebrew: brew install winetricks")
            } actions: {
                Button("Volver a buscar") { store.redetectWine() }
            }
        } else {
            List {
                Section {
                    Text("Winetricks descarga cada componente de su web oficial (Microsoft, etc.) y lo instala solo en esta botella. Instala solo lo que pida el programa.")
                        .font(.callout).foregroundStyle(.secondary)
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
                                    Label("Instalado", systemImage: "checkmark.circle.fill")
                                        .foregroundStyle(.green).labelStyle(.titleAndIcon)
                                } else {
                                    Button("Instalar") { install(c.verb) }.disabled(busy || !bottle.isInitialized)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                Section("Otro componente") {
                    HStack {
                        TextField("Nombre en Winetricks (p. ej. vcrun2019, dxvk, mfc140)", text: $customVerb)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(installCustom)
                        Button("Instalar", action: installCustom)
                            .disabled(busy || customVerb.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                HStack {
                    if loading { ProgressView().controlSize(.small) }
                    Button { Task { await refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless).help("Comprobar qué hay instalado")
                }
                .padding(8)
            }
            .task(id: bottle.isInitialized) { await refresh() }
        }
    }

    private func refresh() async {
        loading = true
        installed = await store.installedComponents(bottle)
        loading = false
    }

    private func install(_ verb: String) {
        Task {
            await store.install(verb, in: bottle)
            await refresh()
        }
    }

    private func installCustom() {
        let verb = customVerb.trimmingCharacters(in: .whitespaces).lowercased()
        guard verb.range(of: #"^[a-z0-9_\-=.]+$"#, options: .regularExpression) != nil else {
            store.logLine("✖︎ «\(customVerb)» no parece un nombre de Winetricks válido.")
            return
        }
        customVerb = ""
        install(verb)
    }
}

// MARK: - Registro

struct LogTab: View {
    @EnvironmentObject var store: BottleStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("Registro detallado de Wine", isOn: $store.verbose)
                    .help("Muestra los mensajes internos de Wine. Útil si un programa no arranca.")
                Spacer()
                Button("Copiar") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.log, forType: .string)
                }
                Button("Limpiar") { store.log = "" }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    Text(store.log.isEmpty ? "Aquí verás lo que hacen Wine y Winetricks." : store.log)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(store.log.isEmpty ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                    Color.clear.frame(height: 1).id("end")
                }
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .onChange(of: store.log) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
                .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
    }
}
