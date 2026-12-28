import SwiftUI
import AnatomyCore
import AnatomyRender

// Sezione Biomeccanica: elenco dei movimenti, comandi di riproduzione,
// opzioni di visualizzazione e scheda del movimento.

extension MuscleRole {
    /// Colore del ruolo nell'interfaccia, lo stesso dato ai muscoli in scena.
    var color: Color {
        guard let c = MotionPlayer.color(of: self) else { return Color.secondary }
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }
}

/// Selettore fra atlante e biomeccanica, in cima alla navigazione.
struct ModeSwitcher: View {
    @Bindable var model: AppModel

    var body: some View {
        Picker("Sezione", selection: Binding(get: { model.mode }, set: { model.setMode($0) })) {
            ForEach(AppModel.Mode.allCases) { mode in
                Text(mode.italianName).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel("Sezione dell'app")
    }
}

/// Movimenti per distretto. Quelli non ancora animati compaiono come tali:
/// la copertura si legge dall'elenco.
struct MovementListView: View {
    @Bindable var model: AppModel
    var onPick: () -> Void = {}

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(model.movementsByDistrict, id: \.district) { group in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.district.italianName.uppercased())
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12).padding(.bottom, 2)
                        ForEach(group.movements) { movement in row(movement) }
                    }
                }
                coverage
            }
            .padding(.vertical, 10)
        }
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func row(_ movement: Movement) -> some View {
        let selected = model.movement?.id == movement.id
        let planned = movement.status == .planned
        Button {
            model.show(movement: movement)
            onPick()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: planned ? "hourglass" : (selected ? "play.circle.fill" : "play.circle"))
                    .font(.system(size: 12))
                    .foregroundStyle(planned ? Color.secondary.opacity(0.6) : (selected ? Color.white : Brand.accent))
                    .frame(width: 16)
                Text(movement.name)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(planned ? Color.secondary : (selected ? Color.white : Color.primary))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if planned {
                    Text("in sviluppo").font(.system(size: 9)).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(selected ? Brand.accent : Color.clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(planned)
        .padding(.horizontal, 4)
        .accessibilityLabel(planned ? "\(movement.name), in sviluppo" : movement.name)
    }

    private var coverage: some View {
        let done = MovementCatalog.complete.count, total = MovementCatalog.movements.count
        let pending = model.movementsPending
        return Text(pending > 0 ? "\(done) movimenti animati su \(total) previsti · preparazione: ne mancano \(pending)"
                                : "\(done) movimenti animati su \(total) previsti")
            .font(.system(size: 10))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 12).padding(.top, 4)
    }
}

/// Riproduzione, pausa, rallentatore, ripetizione e scorrimento manuale.
struct MotionControlsBar: View {
    @Bindable var model: AppModel
    var compact = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button { model.toggleMotionPlayback() } label: {
                    Image(systemName: model.motionPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 34, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .glassPanel(.accent, in: Capsule())
                .help(model.motionPlaying ? "Pausa (spazio)" : "Riproduci (spazio)")
                .accessibilityLabel(model.motionPlaying ? "Pausa" : "Riproduci")

                // Scorrimento manuale: trascinare ferma la riproduzione.
                Slider(value: Binding(get: { model.motionPhase }, set: { model.scrubMotion(to: $0) }), in: 0...0.999)
                    .controlSize(.small)
                    .frame(minWidth: compact ? 90 : 180)
                    .accessibilityLabel("Posizione nel movimento")

                Text("\(Int((model.motionExcursion * 100).rounded()))%")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 38, alignment: .trailing)
                    .help("Escursione: 0% partenza, 100% fine corsa")
            }
            HStack(spacing: 8) {
                Picker("Velocità", selection: Binding(get: { model.motionRate }, set: { model.setMotionRate($0) })) {
                    Text("¼×").tag(0.25)
                    Text("½×").tag(0.5)
                    Text("1×").tag(1.0)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 132)
                .help("Velocità di riproduzione")

                toggle("repeat", "Ripetizione continua", model.motionLoops) { model.setMotionLoops(!model.motionLoops) }
                toggle("scope", "Riporta l'inquadratura sul movimento (R)", false) { model.resetMotionView() }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .glassPanel(.floating, cornerRadius: 16, interactive: false)
        .frame(maxWidth: compact ? .infinity : 420)
    }

    private func toggle(_ symbol: String, _ help: String, _ active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .frame(width: 30, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(active ? Color.white : Color.primary.opacity(0.85))
        .glassPanel(active ? .accent : .control, in: Capsule())
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Che cosa mostrare: scheletro, tendini, antagonisti, stabilizzatori,
/// colori dei ruoli, asse e piano.
struct MotionOptionsRow: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                option("Scheletro", "figure.stand", $model.motionOptions.showSkeleton)
                option("Tendini", "line.diagonal", $model.motionOptions.showTendons)
                option("Asse e piano", "circle.dashed", $model.motionOptions.showAxis)
            }
            HStack(spacing: 6) {
                option("Antagonisti", "arrow.left.arrow.right", $model.motionOptions.showAntagonists)
                option("Stabilizzatori", "lock", $model.motionOptions.showStabilizers)
                option("Colori dei ruoli", "paintpalette", $model.motionOptions.roleColors)
            }
        }
    }

    private func option(_ title: String, _ symbol: String, _ value: Binding<Bool>) -> some View {
        Button { value.wrappedValue.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10))
                Text(title).font(.system(size: 11, weight: .medium)).lineLimit(1)
            }
            .fixedSize()
            .foregroundStyle(value.wrappedValue ? Color.white : Color.secondary)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassPanel(value.wrappedValue ? .accent : .floating, in: Capsule())
        .accessibilityLabel(title)
        .accessibilityValue(value.wrappedValue ? "visibile" : "nascosto")
    }
}

/// Scheda del movimento: azione, articolazioni, piano e asse, ampiezza,
/// muscoli per ruolo, semplificazioni dichiarate e fonti.
struct MovementCard: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            if let m = model.movement {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(m.district.italianName.uppercased())
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        Text(m.name).font(.title3.weight(.semibold))
                    }
                    Text(m.summary).font(.callout).fixedSize(horizontal: false, vertical: true)

                    field("Articolazioni", m.joints)
                    field("Piano e asse", "\(m.plane.italianName). \(m.plane.axisName).")
                    field("Ampiezza fisiologica", m.range)

                    ForEach(m.roleGroups, id: \.role) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Circle().fill(group.role.color).frame(width: 9, height: 9)
                                Text(group.role.italianName).font(.system(size: 12, weight: .semibold))
                            }
                            ForEach(Array(group.units.enumerated()), id: \.offset) { _, unit in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(unit.label).font(.system(size: 12, weight: .medium))
                                    Text(unit.note).font(.system(size: 11)).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.leading, 15)
                            }
                        }
                    }

                    if !m.simplifications.isEmpty {
                        note("Semplificazioni dell'animazione", m.simplifications, symbol: "info.circle")
                    }
                    if !model.movementDiagnostics.isEmpty {
                        note("Limiti del modello 3D", model.movementDiagnostics.joined(separator: "\n"), symbol: "exclamationmark.triangle")
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Fonti").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        ForEach(MovementCatalog.sources.filter { m.sources.contains($0.key) }, id: \.key) { source in
                            Text("• " + source.citation).font(.system(size: 10)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text("Materiale didattico: non sostituisce una valutazione clinica.")
                            .font(.system(size: 10)).foregroundStyle(.tertiary).padding(.top, 2)
                    }
                }
                .padding(Theme.panelPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ContentUnavailableView("Scegli un movimento", systemImage: "figure.walk.motion",
                                       description: Text("L'elenco è organizzato per distretto."))
                    .padding(.top, 40)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func field(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func note(_ title: String, _ text: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Riferimenti di contesto di una vista isolata: mostra, nascondi, opacità.
struct ContextReferenceControl: View {
    @Bindable var model: AppModel
    @State private var showing = false

    var body: some View {
        Button { showing.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: model.contextReferences ? "circle.lefthalf.filled" : "circle.dashed").font(.system(size: 10))
                Text("Contesto").font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(model.contextReferences ? Color.white : Color.secondary)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassPanel(model.contextReferences ? .accent : .floating, in: Capsule())
        .help("Riferimenti anatomici attorno alla struttura isolata")
        .popover(isPresented: $showing, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Riferimenti di contesto", isOn: $model.contextReferences)
                Text("Le ossa vicine restano in vista e si dissolvono allontanandosi dalla struttura isolata.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("Opacità").font(.caption)
                    Slider(value: $model.contextOpacity, in: 0.1...0.9)
                        .disabled(!model.contextReferences)
                        .accessibilityLabel("Opacità dei riferimenti")
                    Text("\(Int(model.contextOpacity * 100))%").font(.caption.monospacedDigit()).frame(width: 34, alignment: .trailing)
                }
            }
            .padding(14)
            .frame(width: 290)
            .presentationCompactAdaptation(.popover)
        }
    }
}
