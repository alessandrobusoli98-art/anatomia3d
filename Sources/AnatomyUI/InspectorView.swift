import SwiftUI
import AnatomyCore

/// Pannello destro: scheda anatomica della struttura selezionata.
/// Ogni campo dichiara la propria provenienza; i campi assenti nei dati
/// vengono segnalati invece di essere riempiti.
struct InspectorView: View {
    @State private var showProvenance = false
    @Bindable var model: AppModel

    var body: some View {
        if model.mode == .biomechanics {
            MovementCard(model: model)
        } else {
            atlasCard
        }
    }

    private var atlasCard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let s = model.primary {
                    header(s)
                    identity(s)
                    if model.selection.count > 1 { multipleSelection }
                    anatomy(s)
                    clinical(s)
                    relations(s)
                    notes(s)
                    coverage(s)
                } else {
                    empty
                }
            }
            .padding(Theme.panelPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 286)
        // Fondo esplicito: la scheda resta leggibile in chiaro e in scuro
        // indipendentemente dal materiale di sistema sotto il pannello.
        .background(Platform.panelBackground)
    }

    // MARK: Intestazione

    private func header(_ s: AnatomyStructure) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(s.displayName)
                    .font(.system(size: 19, weight: .semibold))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    model.toggleBookmark()
                } label: {
                    Image(systemName: model.primaryIsBookmarked ? "bookmark.fill" : "bookmark")
                }
                .buttonStyle(.plain)
                .foregroundStyle(model.primaryIsBookmarked ? Color.accentColor : Color.secondary)
                .help("Aggiungi ai segnalibri")
            }
            HStack(spacing: 6) {
                SystemChip(system: s.system)
                Text("·").foregroundStyle(.quaternary)
                Text(model.regionName(of: s)).font(.caption).foregroundStyle(.secondary)
                if s.laterality != .unpaired {
                    Text("·").foregroundStyle(.quaternary)
                    Text(s.laterality.italianName).font(.caption).foregroundStyle(.secondary)
                }
            }
            // Il pannello si stringe parecchio su iPad in multitasking: se le
            // tre azioni non ci stanno affiancate per intero, restano i soli
            // simboli invece di spezzare le parole a metà.
            GlassGroup(spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    actionRow(s, style: .titleAndIcon)
                    actionRow(s, style: .iconOnly)
                }
                .controlSize(.small)
                .glassButtonStyle()
            }
        }
    }

    /// Le tre azioni rapide sulla struttura selezionata.
    @ViewBuilder
    private func actionRow(_ s: AnatomyStructure, style: ActionLabelStyle) -> some View {
        HStack(spacing: 7) {
            Button { model.focusSelection() } label: {
                actionLabel("Centra", "scope", style)
            }
            .help("Centra la struttura")
            Button { model.isolateSelection() } label: {
                actionLabel("Isola", "square.on.square.dashed", style)
            }
            .help("Mostra solo questa struttura")
            if let mi = s.meshIndex {
                Button {
                    model.setStructureOpacity(model.structureOpacity(mi) < 0.9 ? 1 : 0.35, index: mi)
                } label: {
                    actionLabel("Trasparenza", "circle.lefthalf.filled", style)
                }
                .help("Rendi trasparente la struttura")
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    enum ActionLabelStyle { case titleAndIcon, iconOnly }

    @ViewBuilder
    private func actionLabel(_ title: String, _ symbol: String, _ style: ActionLabelStyle) -> some View {
        switch style {
        case .titleAndIcon:
            Label(title, systemImage: symbol).lineLimit(1)
        case .iconOnly:
            Label(title, systemImage: symbol).labelStyle(.iconOnly)
        }
    }

    // MARK: Nomenclatura

    private func identity(_ s: AnatomyStructure) -> some View {
        let recorded = model.fieldSources(of: s.conceptID)
        return VStack(alignment: .leading, spacing: 9) {
            SectionHeader(title: "NOMENCLATURA")
            if s.nameIT != nil {
                FieldRow(label: "Italiano", value: s.nameIT, source: s.source(of: .nameIT, recorded: recorded))
            } else {
                MissingRow(label: "Italiano")
            }
            FieldRow(label: "Latino", value: s.nameLA, source: s.source(of: .nameLA, recorded: recorded))
            if s.nameLA == nil { MissingRow(label: "Latino") }
            FieldRow(label: "Inglese", value: s.nameEN, source: s.source(of: .nameEN, recorded: recorded))
            if !s.synonyms.isEmpty {
                FieldRow(label: "Sinonimi", value: s.synonyms.joined(separator: ", "),
                         source: s.source(of: .synonyms, recorded: recorded))
            }
            FieldRow(label: "Identificativo", value: s.conceptID, source: .dataset, mono: true)
        }
    }

    private var multipleSelection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "SELEZIONE MULTIPLA (\(model.selection.count))")
            ForEach(model.selection.dropFirst()) { s in
                HStack(spacing: 6) {
                    Circle().fill(Theme.color(s.system)).frame(width: 6, height: 6)
                    Text(s.displayName).font(.caption).lineLimit(1)
                }
            }
        }
    }

    // MARK: Anatomia

    private func anatomy(_ s: AnatomyStructure) -> some View {
        let recorded = model.fieldSources(of: s.conceptID)
        return VStack(alignment: .leading, spacing: 9) {
            SectionHeader(title: "ANATOMIA")
            FieldRow(label: "Descrizione", value: s.descriptionText, source: s.source(of: .description, recorded: recorded))
            FieldRow(label: "Funzione", value: s.function, source: s.source(of: .function, recorded: recorded))
            FieldRow(label: "Origine", value: s.origin, source: s.source(of: .origin, recorded: recorded))
            FieldRow(label: "Inserzione", value: s.insertion, source: s.source(of: .insertion, recorded: recorded))
            FieldRow(label: "Innervazione", value: s.innervation, source: s.source(of: .innervation, recorded: recorded))
            FieldRow(label: "Vascolarizzazione", value: s.bloodSupply, source: s.source(of: .bloodSupply, recorded: recorded))
            if !s.hasExtendedCard {
                Text("Per questa struttura il dataset fornisce nomenclatura e geometria. "
                     + "La scheda descrittiva non è ancora disponibile.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private func clinical(_ s: AnatomyStructure) -> some View {
        if let c = s.clinicalNotes, !c.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                SectionHeader(title: "NOTE CLINICHE")
                Text(c)
                    .font(.callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.orange.opacity(0.65))
                            .frame(width: 2.5)
                            .padding(.vertical, 6)
                            .padding(.leading, 1)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            }
        }
    }

    // MARK: Relazioni e contesto

    @ViewBuilder
    private func relations(_ s: AnatomyStructure) -> some View {
        let ancestry = model.ancestry(of: s.conceptID)
        let related = model.related(to: s.conceptID)
        if !ancestry.isEmpty || !related.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeader(title: "CONTESTO ANATOMICO")
                if !ancestry.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("PARTE DI")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary).tracking(0.6)
                        ForEach(Array(ancestry.prefix(6).enumerated()), id: \.element.id) { idx, node in
                            Button {
                                model.selectConcept(node.id)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.turn.down.right")
                                        .font(.system(size: 8))
                                        .foregroundStyle(.quaternary)
                                        .padding(.leading, CGFloat(idx) * 7)
                                    Text(node.displayName).font(.caption)
                                    if node.meshDescendants > 1 {
                                        Text("\(node.meshDescendants)")
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(.quaternary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                let incoming = related.filter { $0.kind != .partOf }
                if !incoming.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("STRUTTURE CORRELATE")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary).tracking(0.6)
                        ForEach(incoming.prefix(12)) { r in
                            Button {
                                model.selectConcept(r.conceptID)
                            } label: {
                                HStack(spacing: 5) {
                                    Text(r.kind.italianName(incoming: r.incoming)).font(.system(size: 9))
                                        .padding(.horizontal, 4).padding(.vertical, 1)
                                        .background(Color.secondary.opacity(0.12), in: Capsule())
                                    Text(r.name).font(.caption).lineLimit(1)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: Annotazioni

    private func notes(_ s: AnatomyStructure) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "LE MIE ANNOTAZIONI")
            TextEditor(text: $model.noteDraft)
                .font(.callout)
                .frame(minHeight: 54)
                .scrollContentBackground(.hidden)
                .padding(8)
                .glassPanel(.subtle, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous),
                            interactive: false)
            HStack {
                Spacer()
                Button("Salva annotazione") { model.saveNote() }
                    .controlSize(.small)
            }
        }
    }

    // MARK: Copertura dei dati

    private func coverage(_ s: AnatomyStructure) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Divider()
            HStack(spacing: 5) {
                Image(systemName: "info.circle").font(.system(size: 9))
                Text(s.contentSource == .curated
                     ? "Nomenclatura e scheda verificate; geometria da \(s.datasetName)."
                     : s.contentSource == .reconstructed
                     ? "Geometria ricostruita: raccordo interpolato fra la sezione terminale del ventre e l'impronta di inserzione, non un'osservazione del dataset."
                     : "Nomenclatura e geometria da \(s.datasetName).")
                    .font(.system(size: 10))
            }
            .foregroundStyle(.tertiary)
            if model.isShareAlike(s.conceptID) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Licenza del modello: \(GeometryLicense.shareAlikeName)")
                        .font(.system(size: 10, weight: .semibold))
                    Text(GeometryLicense.shareAlikeCredit)
                        .font(.system(size: 9))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Link("Testo della licenza", destination: GeometryLicense.shareAlikeURL)
                        Link("Scarica i modelli liberi", destination: GeometryLicense.openModelsURL)
                    }
                    .font(.system(size: 10))
                }
                .foregroundStyle(.secondary)
                .padding(.vertical, 3)
            }
            if let m = model.manifest {
                Text(m.attribution).font(.system(size: 9)).foregroundStyle(.quaternary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Brand.mark(size: 56)
                .padding(.bottom, 2)
            Text("Nessuna struttura selezionata")
                .font(.headline)
            Text("Fai clic su una struttura nel modello, oppure scegli una voce dall'elenco a sinistra. "
                 + "Doppio clic per centrarla.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let m = model.manifest {
                Divider().padding(.vertical, 4)
                SectionHeader(title: "DATASET ATTIVO")
                Text(m.displayName).font(.callout)
                Text("\(m.structureCount) strutture · \(m.triangleCount.formatted()) triangoli")
                    .font(.caption).foregroundStyle(.secondary)
                Text(m.license).font(.caption).foregroundStyle(.secondary)
                if !m.missingSystems.isEmpty {
                    Text("Sistemi non presenti nel dataset: \(m.missingSystems.joined(separator: ", ")).")
                        .font(.caption).foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // La nota di provenienza va conservata — dice da dove vengono
                // orientamento e scala — ma a 10 punti in grigio quaternario
                // era illeggibile: grigio su grigio che nessuno può leggere
                // non è trasparenza, è solo rumore. Richiusa e leggibile.
                if !m.notes.isEmpty {
                    DisclosureGroup(isExpanded: $showProvenance) {
                        Text(m.notes)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)
                    } label: {
                        Text("Provenienza, orientamento e scala")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.top, 2)
                }
            }
        }
    }
}
