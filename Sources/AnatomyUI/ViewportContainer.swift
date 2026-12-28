import SwiftUI
import simd
import AnatomyCore
import AnatomyRender

/// Area centrale: visualizzatore 3D con i comandi in vetro sovrapposti,
/// l'indicatore di orientamento, l'etichetta che segue il cursore, il controllo
/// degli strati e la misurazione.
struct ViewportContainer: View {
    @Bindable var model: AppModel
    @State private var showDepthControl = true
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var isCompact: Bool { horizontalSizeClass == .compact }
    #else
    private var isCompact: Bool { false }
    #endif

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if let renderer = model.renderer {
                    AnatomyViewportView(
                        renderer: renderer,
                        onSelect: { pixel, modifier in model.handleSelect(at: pixel, modifier: modifier) },
                        onDoubleClick: { pixel in model.handleDoubleClick(at: pixel) },
                        onHover: { pixel in model.handleHover(at: pixel) },
                        onCameraChanged: { },
                        onKey: { key, flags in model.handleKey(key, flags: flags) },
                        onViewReady: { view in model.viewportReady(view) }
                    )
                    .ignoresSafeArea()

                    // In Biomeccanica asse e piano li disegna il renderer, nella scena.
                    if model.mode == .atlas {
                        measurementOverlay(size: geo.size)
                        hoverLabel(in: geo.size)
                    }
                }

                VStack(spacing: 0) {
                    HStack(alignment: .top) {
                        // Su iPhone la figura riempie l'altezza e il capo
                        // arriva in cima: una barra appoggiata lì sopra gli
                        // taglia il cranio. Lì la disegna ContentView, sopra
                        // la barra dei comandi, dove il pollice la raggiunge.
                        if !isCompact { OrientationBar(model: model) }
                        Spacer(minLength: 12)
                        if model.showStatistics { statisticsPanel }
                    }
                    Spacer(minLength: 0)
                    // Su schermi larghi i comandi stanno negli angoli;
                    // su iPhone sono nella barra inferiore dell'app.
                    if model.mode == .biomechanics {
                        // Comandi del movimento: opzioni a sinistra, riproduzione al centro.
                        if !isCompact {
                            // Affiancati se c'è spazio, altrimenti le opzioni
                            // sopra la barra (iPad in verticale, finestre strette).
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .bottom, spacing: 12) {
                                    MotionOptionsRow(model: model)
                                    Spacer(minLength: 12)
                                    MotionControlsBar(model: model)
                                }
                                VStack(alignment: .leading, spacing: 10) {
                                    MotionOptionsRow(model: model)
                                    MotionControlsBar(model: model)
                                }
                            }
                        }
                    } else if !isCompact {
                        HStack(alignment: .bottom) {
                            statusChips
                            Spacer(minLength: 12)
                            viewportTools
                        }
                    }
                }
                .padding(16)

                if showDepthControl && model.mode == .atlas {
                    depthControl
                        .padding(.leading, 16)
                        .frame(maxHeight: .infinity, alignment: .center)
                }
            }
        }
        .background(Color.black.opacity(0.001))
        .overlay(alignment: .top) {
            if let preset = model.viewHint {
                ViewHintBanner(preset: preset)
                    .padding(.top, 12)
                    .allowsHitTesting(false)
            } else if model.downloadStage != nil || (model.datasetUpdate != nil && !model.datasetUpdateDismissed) {
                // Sulle finestre larghe in alto c'è la barra delle viste:
                // l'avviso scende sotto, invece di coprirla.
                DatasetUpdateBanner(model: model)
                    .padding(.top, isCompact ? 12 : 64)
            } else if let release = appUpdateToShow {
                AppUpdateBanner(model: model, release: release)
                    .padding(.top, isCompact ? 12 : 64)
            }
        }
    }

    /// Versione più recente dell'app da segnalare: solo su Mac, dove
    /// l'aggiornamento si scarica dal sito.
    private var appUpdateToShow: DatasetCatalog.AppRelease? {
        #if os(macOS)
        model.appUpdateDismissed ? nil : model.availableUpdate
        #else
        nil
        #endif
    }

    // MARK: Orientamento

    // MARK: Strumenti

    private var viewportTools: some View {
        // Scorre in orizzontale: su finestre strette non esce mai dai bordi.
        ScrollView(.horizontal, showsIndicators: false) {
            toolRow
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(maxWidth: 560, alignment: .trailing)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var toolRow: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 4) {
                toolButton("arrow.counterclockwise", "Ripristina la vista (R)") { model.resetAll() }
                toolButton("viewfinder", "Inquadra tutto (⌘0)") { model.frameAll() }
                toolButton("scope", "Centra la selezione (F)") { model.focusSelection() }

                separator

                toolButton("square.on.square.dashed", "Isola la selezione (I)",
                           active: model.isolationActive) {
                    model.isolationActive ? model.clearIsolation() : model.isolateSelection()
                }
                toolButton(model.ghostOthers ? "circle.dotted.circle.fill" : "circle.dotted.circle",
                           "Sfuma le strutture non selezionate (G)", active: model.ghostOthers) {
                    model.setGhostOthers(!model.ghostOthers)
                }
                toolButton(model.measureMode ? "ruler.fill" : "ruler",
                           "Misura distanze (M)", active: model.measureMode) {
                    model.setMeasureMode(!model.measureMode)
                    if !model.measureMode { model.clearMeasurement() }
                }

                separator

                toolButton(model.showLabels ? "tag.fill" : "tag",
                           "Nomi al passaggio del cursore", active: model.showLabels) {
                    model.showLabels.toggle()
                    Preferences.shared.showLabels = model.showLabels
                }
                toolButton("camera", "Esporta immagine ad alta risoluzione (⇧⌘S)") {
                    model.exportScreenshot(scale: 2)
                }
                toolButton(model.darkBackground ? "moon.fill" : "sun.max.fill",
                           model.darkBackground ? "Passa a sfondo chiaro" : "Passa a sfondo scuro") {
                    model.darkBackground.toggle()
                    model.renderer?.isDarkBackground = model.darkBackground
                    Preferences.shared.darkBackground = model.darkBackground
                    model.redraw()
                }

                separator

                qualityMenu
            }
            .padding(5)
        }
        .glassPanel(.floating, cornerRadius: 20, interactive: false)
    }

    private var separator: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 1, height: 18)
            .padding(.horizontal, 2)
    }

    private var qualityMenu: some View {
        Menu {
            Picker("Resa", selection: Binding(get: { model.quality }, set: { model.setQuality($0) })) {
                ForEach(RenderQuality.allCases, id: \.rawValue) { q in
                    Text(q.italianName).tag(q)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Picker("Sfondo chiaro", selection: Binding(get: { model.backgroundPalette },
                                                       set: { model.setBackgroundPalette($0) })) {
                ForEach(BackgroundPalette.allCases, id: \.rawValue) { p in
                    Text(p.italianName).tag(p)
                }
            }
            .pickerStyle(.menu)
            Divider()
            Toggle("Occhi e denti sempre in scena", isOn: $model.showEyesAndTeeth)
            Toggle("Statistiche di rendering", isOn: $model.showStatistics)
            Toggle("Controllo degli strati", isOn: $showDepthControl)
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 12))
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 30)
        .glassPanel(.control, in: Capsule())
        .help("Qualità di resa e opzioni della vista")
    }

    private func toolButton(_ symbol: String, _ help: String, active: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(active ? Color.white : Color.primary.opacity(0.85))
        .glassPanel(active ? .accent : .control, in: Capsule())
        .help(help)
    }

    // MARK: Controllo degli strati

    private var depthControl: some View {
        GlassGroup(spacing: 8) {
            VStack(spacing: 4) {
                Text("STRATI")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.5)
                    .padding(.bottom, 2)
                ForEach(Array(Self.depthLevels.enumerated()), id: \.offset) { index, level in
                    let active = model.layerDepthMin == index
                    Button {
                        model.setLayerDepthMin(index)
                    } label: {
                        Image(systemName: level.symbol)
                            .font(.system(size: 12))
                            .frame(width: 28, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(active ? Color.white : Color.primary.opacity(0.8))
                    .glassPanel(active ? .accent : .control, in: Capsule())
                    .help(level.title)
                }
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 6)
        }
        .glassPanel(.floating, cornerRadius: 20, interactive: false)
    }

    /// Profondità anatomica: ogni gradino toglie lo strato più superficiale.
    static let depthLevels: [(symbol: String, title: String)] = [
        ("square.3.layers.3d", "Tutti gli strati"),
        ("square.3.layers.3d.top.filled", "Senza cute"),
        ("square.2.layers.3d", "Senza muscoli superficiali"),
        ("square.2.layers.3d.bottom.filled", "Senza tendini e vasi superficiali"),
        ("square.3.layers.3d.bottom.filled", "Strutture profonde"),
        ("figure.stand", "Solo scheletro"),
    ]

    // MARK: Stato

    private var statusChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.measureMode { measurementReadout }
            HStack(spacing: 8) {
                chip {
                    HStack(spacing: 6) {
                        Image(systemName: "cube.transparent").font(.system(size: 10))
                        Text(model.orientationLabel).font(.system(size: 11, weight: .medium))
                    }
                }
                if let district = model.district {
                    Button { model.showDistrict(nil) } label: {
                        chip(tinted: true) {
                            HStack(spacing: 5) {
                                Image(systemName: "figure.stand").font(.system(size: 10))
                                Text(district.italianName).font(.system(size: 11, weight: .medium))
                                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Torna al corpo intero")
                }
                if model.isolationActive {
                    Button { model.clearIsolation() } label: {
                        chip(tinted: true) {
                            HStack(spacing: 5) {
                                Image(systemName: "square.on.square.dashed").font(.system(size: 10))
                                Text("Isolamento").font(.system(size: 11, weight: .medium))
                                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    ContextReferenceControl(model: model)
                }
                if model.hiddenCount > 0 {
                    Button { model.showHidden() } label: {
                        chip {
                            HStack(spacing: 5) {
                                Image(systemName: "eye.slash").font(.system(size: 10))
                                Text("\(model.hiddenCount) nascoste").font(.system(size: 11))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func chip<C: View>(tinted: Bool = false, @ViewBuilder content: () -> C) -> some View {
        content()
            .foregroundStyle(tinted ? Color.white : Color.secondary)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .glassPanel(tinted ? .accent : .floating, in: Capsule(), interactive: false)
    }

    private var measurementReadout: some View {
        HStack(spacing: 8) {
            Image(systemName: "ruler").font(.system(size: 11))
            if let d = model.measureDistanceMM {
                Text(String(format: "%.1f mm", d))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                Text(String(format: "%.2f cm", d / 10))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                Button("Azzera") { model.clearMeasurement() }
                    .buttonStyle(.plain).font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tint)
            } else {
                Text("Fai clic su due punti del modello")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .glassPanel(.floating, in: Capsule(), interactive: false)
    }

    // MARK: Etichetta al passaggio del cursore

    @ViewBuilder
    private func hoverLabel(in size: CGSize) -> some View {
        if let label = model.hoveredLabel, let point = model.hoveredPoint {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .glassPanel(.floating, in: Capsule(), interactive: false)
                .fixedSize()
                .position(x: min(max(point.x, 90), size.width - 90),
                          y: max(point.y - 26, 20))
                .allowsHitTesting(false)
                .transition(.opacity)
                .animation(.easeOut(duration: 0.12), value: label)
        }
    }

    // MARK: Statistiche

    private var statisticsPanel: some View {
        VStack(alignment: .trailing, spacing: 3) {
            statRow("FPS", String(format: "%.0f", model.stats.fps))
            statRow("frame", String(format: "%.2f ms", model.stats.frameTimeMS))
            statRow("triangoli", model.stats.triangles.formatted())
            statRow("draw call", "\(model.stats.drawCalls)")
            statRow("strutture", "\(model.stats.visibleStructures)")
            statRow("escluse", "\(model.stats.culledStructures)")
            statRow("GPU", "\(model.stats.gpuMemoryMB) MB")
        }
        .padding(10)
        .glassPanel(.floating, cornerRadius: 14, interactive: false)
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 9)).foregroundStyle(.tertiary)
            Text(value).font(.system(size: 10, weight: .medium, design: .monospaced))
                .frame(minWidth: 56, alignment: .trailing)
        }
    }

    // MARK: Misurazione disegnata sopra la scena

    @ViewBuilder
    private func measurementOverlay(size: CGSize) -> some View {
        let points = model.measurePointsOnScreen(viewSize: SIMD2(Float(size.width), Float(size.height)))
        Canvas { context, _ in
            guard !points.isEmpty else { return }
            if points.count == 2 {
                var path = Path()
                path.move(to: CGPoint(x: CGFloat(points[0].x), y: CGFloat(points[0].y)))
                path.addLine(to: CGPoint(x: CGFloat(points[1].x), y: CGFloat(points[1].y)))
                context.stroke(path, with: .color(.black.opacity(0.45)),
                               style: StrokeStyle(lineWidth: 3, dash: [5, 4]))
                context.stroke(path, with: .color(.orange),
                               style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            for p in points {
                let r: CGFloat = 4.5
                let rect = CGRect(x: CGFloat(p.x) - r, y: CGFloat(p.y) - r, width: r * 2, height: r * 2)
                context.stroke(Path(ellipseIn: rect.insetBy(dx: -2, dy: -2)),
                               with: .color(.black.opacity(0.5)), lineWidth: 3)
                context.fill(Path(ellipseIn: rect), with: .color(.orange))
                context.stroke(Path(ellipseIn: rect.insetBy(dx: -1.5, dy: -1.5)),
                               with: .color(.white.opacity(0.95)), lineWidth: 1.2)
            }
        }
        .allowsHitTesting(false)
    }
}
