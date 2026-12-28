import SwiftUI
import AnatomyCore
import AnatomyRender

/// Finestra principale: navigazione anatomica a sinistra, visualizzatore 3D al
/// centro, scheda anatomica a destra.
public struct ContentView: View {
    @State private var model = AppModel()
    #if os(macOS)
    @State private var showInspector = true
    #else
    // Su iPad la scheda si apre quando serve: il visualizzatore parte intero.
    @State private var showInspector = false
    #endif
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    public init() {}

    /// La schermata di apertura copre tutto finché il marchio non si è
    /// rivelato. Vive qui e non nella scena, perché deve stare sopra ogni
    /// pannello e sparire una volta sola per avvio.
    @State private var introDone = false

    public var body: some View {
        ZStack {
            Group {
                #if os(iOS)
                if horizontalSizeClass == .compact {
                    compactLayout
                } else {
                    splitLayout
                }
                #else
                splitLayout
                #endif
            }

            if !introDone {
                GlassRevealScreen {
                    withAnimation(.easeOut(duration: 0.55)) { introDone = true }
                }
                .transition(.opacity)
                .zIndex(10)
            }
        }
        #if os(macOS)
        // Durante il rivelo la barra della finestra sparisce: lasciarla
        // significherebbe aprire su mezzo marchio e mezza barra degli
        // strumenti, con i comandi di un atlante che non si vede ancora.
        .toolbar(introDone ? .automatic : .hidden, for: .windowToolbar)
        #endif
        .onAppear {
            // Apertura su una struttura precisa: serve alle verifiche
            // dell'interfaccia e alla cattura delle immagini di presentazione.
            if let concept = ProcessInfo.processInfo.environment["ANATOMY_SELECT"], !concept.isEmpty {
                AppModel.selectOnLaunch = concept
            }
            if let d = ProcessInfo.processInfo.environment["ANATOMY_DISTRICT"], !d.isEmpty {
                AppModel.districtOnLaunch = d
            }
            if let v = ProcessInfo.processInfo.environment["ANATOMY_VIEWHINT"],
               let preset = OrbitCamera.Preset(rawValue: v) {
                model.showViewHint(preset)
            }
            model.bootstrap()
            #if os(macOS)
            if ProcessInfo.processInfo.environment["ANATOMY_DIAG"] == "1" { startDiagnostics() }
            #endif
        }
        .onDisappear { model.persistViewState() }
        #if os(macOS)
        .focusedSceneValue(\.appModel, model)
        #endif
    }

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showNavigationSheet = false
    @State private var showInspectorSheet = false
    @State private var showDistrictSheet = false
    @State private var showMotionOptions = false
    /// Parte bassa dello schermo occupata dalle barre su iPhone: ciò che si
    /// inquadra resta sopra, invece di finire sotto i pulsanti.
    private static let compactBarsShare: Float = 0.2

    /// iPhone: il modello occupa tutto lo schermo, i pannelli salgono dal basso.
    private var compactLayout: some View {
        ZStack(alignment: .bottom) {
            detail
                .ignoresSafeArea(edges: .bottom)
            // Senza un modello in scena le barre non comanderebbero niente, e
            // coprirebbero la schermata iniziale.
            if case .ready = model.phase {
                VStack(spacing: 8) {
                    if let district = model.district {
                        Button { model.showDistrict(nil) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "figure.stand").font(.system(size: 11))
                                Text(district.italianName).font(.system(size: 12, weight: .medium))
                                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .glassPanel(.accent, in: Capsule(), interactive: false)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Torna al corpo intero")
                    }
                    OrientationBar(model: model)
                    if model.mode == .biomechanics { motionCompactBar } else { compactBar }
                }
            }
        }
        .sheet(isPresented: $showNavigationSheet) {
            NavigationStack {
                SidebarView(model: model, onMovementPicked: { showNavigationSheet = false })
                    .navigationTitle(model.mode == .biomechanics ? "Biomeccanica" : "Anatomia")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fine") { showNavigationSheet = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .onAppear { model.obscuredBottom = Self.compactBarsShare }
        .onChange(of: showInspectorSheet || showNavigationSheet || showDistrictSheet) { _, open in
            model.obscuredBottom = open ? 0.5 : Self.compactBarsShare
        }
        .sheet(isPresented: $showDistrictSheet) {
            NavigationStack {
                ScrollView {
                    DistrictPicker(model: model, height: 250) {
                        model.obscuredBottom = Self.compactBarsShare
                        showDistrictSheet = false
                    }
                    .padding(.vertical, 12)
                }
                .navigationTitle("Distretti")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fine") { showDistrictSheet = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showInspectorSheet) {
            NavigationStack {
                InspectorView(model: model)
                    .navigationTitle(model.mode == .biomechanics ? "Movimento" : (model.primary?.displayName ?? "Scheda"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fine") { showInspectorSheet = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .onChange(of: model.selection.count) { _, count in
            guard count > 0 else { return }
            // Su iPhone la scheda copre metà schermo: la struttura appena
            // scelta si inquadra nella metà superiore, sopra il pannello.
            model.obscuredBottom = 0.5
            model.focusSelection()
            showInspectorSheet = true
        }
    }

    /// Barra inferiore compatta: apre navigazione e scheda, e tiene a portata
    /// di pollice le azioni usate più spesso.
    private var compactBar: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 6) {
                compactButton("list.bullet.indent", "Sistemi, strutture e biomeccanica") {
                    showNavigationSheet = true
                }
                compactButton("figure.stand", "Distretti", active: model.district != nil) {
                    showDistrictSheet = true
                }
                .disabled(!model.hasDistricts)
                compactButton("info.circle", "Scheda anatomica") {
                    showInspectorSheet = true
                }
                .disabled(model.selection.isEmpty)
                compactButton("scope", "Centra") { model.focusSelection() }
                    .disabled(model.selection.isEmpty)
                compactButton("square.on.square.dashed", "Isola",
                              active: model.isolationActive) {
                    model.isolationActive ? model.clearIsolation() : model.isolateSelection()
                }
                compactButton("arrow.counterclockwise", "Ripristina") { model.resetAll() }
                compactMenu
            }
            .padding(6)
        }
        .glassPanel(.floating, cornerRadius: 22, interactive: false)
        .padding(.bottom, 10)
    }

    /// Resto dei comandi, raccolto in un menu per non affollare la barra.
    private var compactMenu: some View {
        Menu {
            Toggle("Misurazione", isOn: $model.measureMode)
            Toggle("Sfuma le altre strutture", isOn: Binding(
                get: { model.ghostOthers }, set: { model.setGhostOthers($0) }))
            Divider()
            Button {
                model.exportScreenshot(scale: 2)
            } label: { Label("Esporta immagine", systemImage: "square.and.arrow.up") }
            Button {
                model.darkBackground.toggle()
                model.renderer?.isDarkBackground = model.darkBackground
                Preferences.shared.darkBackground = model.darkBackground
                model.redraw()
            } label: {
                Label(model.darkBackground ? "Sfondo chiaro" : "Sfondo scuro",
                      systemImage: model.darkBackground ? "sun.max" : "moon")
            }
            Divider()
            Picker("Resa", selection: Binding(get: { model.quality }, set: { model.setQuality($0) })) {
                ForEach(RenderQuality.allCases, id: \.rawValue) { q in Text(q.italianName).tag(q) }
            }
            Toggle("Occhi e denti sempre in scena", isOn: $model.showEyesAndTeeth)
            Toggle("Statistiche di rendering", isOn: $model.showStatistics)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17))
                .frame(width: 46, height: 40)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 46)
        .foregroundStyle(Color.primary.opacity(0.9))
        .glassPanel(.control, in: Capsule())
    }

    /// iPhone, sezione Biomeccanica: riproduzione a portata di pollice, con
    /// elenco dei movimenti, scheda e opzioni nei fogli.
    private var motionCompactBar: some View {
        VStack(spacing: 8) {
            MotionControlsBar(model: model, compact: true)
            GlassGroup(spacing: 8) {
                HStack(spacing: 6) {
                    compactButton("list.bullet", "Movimenti") { showNavigationSheet = true }
                    compactButton("info.circle", "Scheda del movimento") { showInspectorSheet = true }
                    compactButton("slider.horizontal.3", "Cosa mostrare") { showMotionOptions = true }
                    compactButton("xmark", "Torna all'atlante") { model.setMode(.atlas) }
                }
                .padding(6)
            }
        }
        .padding(.horizontal, 10)
        .sheet(isPresented: $showMotionOptions) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Cosa mostrare").font(.headline)
                MotionOptionsRow(model: model)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .presentationDetents([.height(190)])
            .presentationDragIndicator(.visible)
        }
    }

    private func compactButton(_ symbol: String, _ label: String, active: Bool = false,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .frame(width: 46, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(active ? Color.white : Color.primary.opacity(0.9))
        .glassPanel(active ? .accent : .control, in: Capsule())
        .accessibilityLabel(label)
    }
    #endif

    /// iPad e Mac: i tre pannelli affiancati.
    private var splitLayout: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            Group {
                if case .ready = model.phase {
                    SidebarView(model: model)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Anatomy 3D Pro").font(.headline)
                        Text("Nessun dataset caricato.").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding()
                    .frame(minWidth: 240)
                }
            }
            .navigationSplitViewColumnWidth(min: 238, ideal: 272, max: 400)
        } detail: {
            detail
                .inspector(isPresented: $showInspector) {
                    InspectorView(model: model)
                        .inspectorColumnWidth(min: 286, ideal: 322, max: 460)
                }
                .toolbar { toolbarContent }
        }
        .navigationTitle(title)
        #if os(macOS)
        .navigationSubtitle(subtitle)
        .frame(minWidth: 1120, minHeight: 700)
        #else
        .onChange(of: model.selection.count) { _, count in
            if count > 0 { showInspector = true }
        }
        #endif
    }

    #if os(macOS)
    /// Diagnostica a richiesta: stampa periodicamente lo stato del renderer.
    /// Serve a verificare dall'esterno che la finestra stia davvero disegnando.
    private func startDiagnostics() {
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            let st = model.stats
            let frames = model.renderer?.framesRendered ?? 0
            let view = model.metalView
            let size = view.map { "\(Int($0.drawableSize.width))×\(Int($0.drawableSize.height))" } ?? "nessuna vista"
            let line = "DIAG frame=\(frames) fps=\(Int(st.fps)) ms=\(String(format: "%.2f", st.frameTimeMS)) "
                + "triangoli=\(st.triangles) draw=\(st.drawCalls) strutture=\(st.visibleStructures) "
                + "escluse=\(st.culledStructures) drawable=\(size)\n"
            FileHandle.standardError.write(line.data(using: .utf8)!)
            if let path = ProcessInfo.processInfo.environment["ANATOMY_DIAG_FILE"],
               let data = line.data(using: .utf8) {
                if let h = FileHandle(forWritingAtPath: path) {
                    h.seekToEndOfFile(); h.write(data); try? h.close()
                } else {
                    try? data.write(to: URL(fileURLWithPath: path))
                }
            }
        }
    }
    #endif

    private var title: String {
        model.primary?.displayName ?? "Anatomy 3D Pro"
    }

    private var subtitle: String {
        switch model.phase {
        case .ready:
            if let s = model.primary {
                return "\(s.system.italianName) · \(s.conceptID)"
            }
            return model.manifest.map { "\($0.structureCount) strutture · \($0.displayName)" } ?? ""
        case .loading:     return "Caricamento del dataset…"
        case .importing:   return "Importazione in corso…"
        case .noDataset:   return "Nessun dataset installato"
        case .failed:      return "Errore"
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch model.phase {
        case .ready:
            ViewportContainer(model: model)
        case .loading:
            ProgressView("Caricamento del dataset anatomico…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .noDataset, .importing, .failed:
            DatasetSetupView(model: model)
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup {
            if case .ready = model.phase {
                Button {
                    model.isolateSelection()
                } label: { Label("Isola", systemImage: "square.on.square.dashed") }
                .help("Mostra solo la selezione (I)")
                .disabled(model.selection.isEmpty)

                Button {
                    model.clearIsolation()
                } label: { Label("Fine isolamento", systemImage: "square.on.square") }
                .help("Esci dall'isolamento")
                .disabled(!model.isolationActive)

                Button {
                    model.hideSelection()
                } label: { Label("Nascondi", systemImage: "eye.slash") }
                .help("Nascondi la selezione (H)")
                .disabled(model.selection.isEmpty)

                Divider()

                Button {
                    model.setGhostOthers(!model.ghostOthers)
                } label: {
                    Label("Focus", systemImage: model.ghostOthers ? "circle.dotted.circle.fill" : "circle.dotted.circle")
                }
                .help("Sfuma ciò che non è selezionato (G)")

                Menu {
                    ForEach(OrbitCamera.Preset.allCases, id: \.rawValue) { p in
                        Button(p.italianName) { model.apply(preset: p) }
                    }
                    Divider()
                    Button("Inquadra tutto") { model.frameAll() }
                    Button("Ripristina la vista") { model.resetAll() }
                } label: {
                    Label("Vista", systemImage: "cube")
                }

                Spacer()

                Button {
                    showInspector.toggle()
                } label: { Label("Scheda anatomica", systemImage: "sidebar.trailing") }
            }
        }
    }
}

/// Valore condiviso con i comandi del menu principale.
struct AppModelFocusKey: FocusedValueKey {
    typealias Value = AppModel
}

extension FocusedValues {
    var appModel: AppModel? {
        get { self[AppModelFocusKey.self] }
        set { self[AppModelFocusKey.self] = newValue }
    }
}

/// Comandi del menu principale: scorciatoie da tastiera standard di macOS.
public struct AnatomyCommands: Commands {
    @FocusedValue(\.appModel) private var model

    public init() {}

    public var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Esporta immagine…") { model?.exportScreenshot(scale: 2) }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(model == nil)
        }
        CommandMenu("Vista") {
            ForEach(Array(OrbitCamera.Preset.allCases.enumerated()), id: \.element.rawValue) { index, preset in
                Button(preset.italianName) { model?.apply(preset: preset) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
            Divider()
            Button("Inquadra tutto") { model?.frameAll() }
                .keyboardShortcut("0", modifiers: .command)
            Button("Centra la selezione") { model?.focusSelection() }
                .keyboardShortcut("f", modifiers: [.command, .option])
            Button("Ripristina la vista") { model?.resetAll() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Divider()
            Toggle("Statistiche di rendering", isOn: Binding(
                get: { model?.showStatistics ?? false },
                set: { model?.showStatistics = $0 }))
        }
        CommandMenu("Anatomia") {
            Button("Isola la selezione") { model?.isolateSelection() }
                .keyboardShortcut("i", modifiers: .command)
            Button("Esci dall'isolamento") { model?.clearIsolation() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Nascondi la selezione") { model?.hideSelection() }
                .keyboardShortcut("h", modifiers: [.command, .option])
            Button("Mostra tutte le strutture") { model?.showHidden() }
            Divider()
            Button("Mostra tutti i sistemi") { model?.showAllSystems() }
            Button("Deseleziona") { model?.clearSelection() }
                .keyboardShortcut(.escape, modifiers: [])
            Divider()
            Toggle("Misurazione", isOn: Binding(
                get: { model?.measureMode ?? false },
                set: { model?.setMeasureMode($0) }))
                .keyboardShortcut("m", modifiers: [.command, .shift])
        }
    }
}
