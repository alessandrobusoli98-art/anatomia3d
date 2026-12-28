import SwiftUI
#if os(macOS)
import AppKit
#endif
import AnatomyCore
import AnatomyImport

/// Schermata iniziale quando non c'è nessun dataset installato.
/// L'app non mostra un corpo umano inventato: spiega quali dati servono,
/// da dove prenderli e con quale licenza.
struct DatasetSetupView: View {
    @Bindable var model: AppModel
    @State private var showGenericImport = false
    @State private var showManualImport = false
    @State private var genericName = ""
    @State private var genericLicense = ""
    @State private var genericAttribution = ""
    @State private var genericSource = ""
    @State private var genericInput: URL?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    struct Picker: Identifiable {
        let id = UUID()
        let allowFiles: Bool
        let completion: (URL) -> Void
    }
    @State private var pendingPick: Picker?
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header

                if case .importing(let fraction, let message) = model.phase {
                    importProgress(fraction, message)
                } else if let stage = model.downloadStage {
                    downloadProgress(stage)
                } else {
                    downloadCard
                    if !model.installedDatasets.isEmpty { installedList }
                    manualImport
                    if case .failed(let message) = model.phase { errorBox(message) }
                }
            }
            .padding(isCompact ? 18 : 34)
            .frame(maxWidth: 760, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .task { if model.catalog == nil { model.refreshCatalog() } }
        #if os(iOS)
        .fileImporter(isPresented: Binding(get: { pendingPick != nil },
                                           set: { if !$0 { pendingPick = nil } }),
                      allowedContentTypes: pendingPick?.allowFiles == true ? [.folder, .item] : [.folder]) { result in
            if case .success(let url) = result {
                let accessed = url.startAccessingSecurityScopedResource()
                pendingPick?.completion(url)
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            pendingPick = nil
        }
        #endif
    }

    /// Su iPhone l'intestazione si impila e rimpicciolisce: su una colonna
    /// stretta il marchio da 96 punti accanto a un titolo da 30 mangerebbe
    /// mezzo schermo prima di arrivare al pulsante.
    @ViewBuilder
    private var header: some View {
        if isCompact {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 13) {
                    Brand.mark(size: 54)
                    Text("Anatomy 3D Pro")
                        .font(.system(size: 24, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(headerText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            HStack(alignment: .top, spacing: 20) {
                Brand.mark(size: 96)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Anatomy 3D Pro")
                        .font(.system(size: 30, weight: .semibold))
                    Text(headerText)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private let headerText = "Atlante anatomico tridimensionale. Scarica l'atlante una volta sola: da quel momento l'app funziona completamente offline."

    private var isCompact: Bool {
        #if os(iOS)
        return horizontalSizeClass == .compact
        #else
        return false
        #endif
    }

    // MARK: - Atlante scaricabile

    private var downloadCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let entry = model.catalog?.datasets.first {
                HStack(spacing: 9) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.title2).foregroundStyle(Brand.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.displayName).font(.headline)
                        Text("\(entry.structureCount.formatted()) strutture separate · \(entry.triangleCount.formatted()) triangoli")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }

                Text("Ogni struttura è una mesh a sé, selezionabile e isolabile, con identificativo FMA e nome italiano, latino e inglese. Scheletro, muscoli, vasi, nervi, visceri.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) {
                        factLabel("Download", byteText(entry.archiveBytes))
                        factLabel("Su disco", byteText(entry.installedBytes))
                        factLabel("Licenza", entry.license)
                        Spacer(minLength: 0)
                    }
                    VStack(alignment: .leading, spacing: 9) {
                        factLabel("Download", byteText(entry.archiveBytes))
                        factLabel("Su disco", byteText(entry.installedBytes))
                        factLabel("Licenza", entry.license)
                    }
                }

                Button {
                    model.downloadDataset(entry)
                } label: {
                    Label("Scarica l'atlante (\(byteText(entry.archiveBytes)))",
                          systemImage: "arrow.down.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Text(entry.attribution)
                    .font(.caption2).foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)

            } else if model.isLoadingCatalog {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Lettura del catalogo…").font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

            } else {
                HStack(spacing: 9) {
                    Image(systemName: "wifi.slash").font(.title3).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Catalogo non raggiungibile").font(.headline)
                        Text(model.catalogError ?? "Controlla la connessione, oppure importa un dataset da file.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button("Riprova") { model.refreshCatalog() }
                }
            }
        }
        .padding(18)
        .glassPanel(.subtle, in: RoundedRectangle(cornerRadius: 16, style: .continuous),
                    interactive: false)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(Brand.accent.opacity(0.35), lineWidth: 1))
    }

    private func factLabel(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold)).tracking(0.6)
                .foregroundStyle(.tertiary)
            Text(value).font(.callout.monospacedDigit())
        }
    }

    private func byteText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func downloadProgress(_ stage: DatasetDownload.Stage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if case .failed(let message) = stage {
                errorBox(message)
                HStack {
                    Button("Riprova") {
                        model.cancelDownload()
                        if let e = model.catalog?.datasets.first { model.downloadDataset(e) }
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Annulla") { model.cancelDownload() }
                }
            } else {
                Text(stageTitle(stage)).font(.headline)
                ProgressView(value: stage.fraction)
                HStack {
                    Text(stageDetail(stage)).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Annulla") { model.cancelDownload() }
                        .buttonStyle(.borderless)
                }
                Text("L'archivio viene verificato con la sua firma SHA-256 prima di essere installato. Se la connessione cade, il download riprende da dove si era interrotto.")
                    .font(.caption).foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 14))
    }

    private func stageTitle(_ stage: DatasetDownload.Stage) -> String {
        switch stage {
        case .preparing:   return "Avvio del download"
        case .downloading: return "Scaricamento dell'atlante"
        case .verifying:   return "Verifica dell'archivio"
        case .installing:  return "Installazione"
        case .done:        return "Completato"
        case .failed:      return "Download non riuscito"
        }
    }

    private func stageDetail(_ stage: DatasetDownload.Stage) -> String {
        switch stage {
        case .downloading(let received, let total):
            return "\(byteText(received)) di \(byteText(total))"
        case .verifying:  return "Confronto della firma SHA-256"
        case .installing: return "Scrittura dei dati sul disco"
        default:          return "…"
        }
    }

    /// L'importazione manuale resta disponibile ma non è più la strada
    /// principale: serve a chi ha già i file o usa un dataset proprio.
    private var manualImport: some View {
        DisclosureGroup(isExpanded: $showManualImport) {
            VStack(alignment: .leading, spacing: 18) {
                bodyParts3DCard
                genericCard
            }
            .padding(.top, 12)
        } label: {
            Label("Importa un dataset da file", systemImage: "folder")
                .font(.callout)
        }
    }

    private var bodyParts3DCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "shippingbox").font(.title3)
                Text("BodyParts3D 4.0 — consigliato").font(.headline)
            }
            Text("2.234 mesh anatomiche separate con identificativi FMA, pubblicate dal Database Center for Life Science (Giappone) con licenza CC BY 4.0: ridistribuibili con attribuzione.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 5) {
                Text("1. Scarica questi file dalla pagina ufficiale:").font(.callout)
                Text("isa_BP3D_4.0_obj_99.zip · isa_parts_list_e.txt · isa_inclusion_relation_list.txt · isa_element_parts.txt · partof_parts_list_e.txt · partof_inclusion_relation_list.txt · partof_element_parts.txt")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("2. Estrai l'archivio e tieni tutto nella stessa cartella.").font(.callout)
                Text("3. Scegli quella cartella qui sotto.").font(.callout)
            }
            .padding(12)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.corner))

            HStack(spacing: 10) {
                Link(destination: URL(string: BodyParts3DImporter.sourceURL)!) {
                    Label("Apri la pagina del dataset", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.bordered)
                Button {
                    chooseDirectory { url in model.importBodyParts3D(from: url) }
                } label: {
                    Label("Scegli la cartella e importa", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .glassPanel(.subtle, in: RoundedRectangle(cornerRadius: 16, style: .continuous),
                    interactive: false)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.separator.opacity(0.6)))
    }

    private var genericCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "cube").font(.title3)
                Text("Altro dataset (glTF, GLB, USD, USDZ, STL, PLY, OBJ)").font(.headline)
            }
            Text("Ogni oggetto nominato del file diventa una struttura selezionabile. Provenienza e licenza vengono registrate nel dataset importato.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if showGenericImport {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Nome del dataset", text: $genericName)
                    TextField("Licenza (es. CC BY 4.0)", text: $genericLicense)
                    TextField("Testo di attribuzione richiesto dalla licenza", text: $genericAttribution)
                    TextField("Indirizzo della fonte", text: $genericSource)
                    HStack {
                        Button("Scegli file o cartella…") {
                            chooseDirectory(allowFiles: true) { url in genericInput = url }
                        }
                        if let u = genericInput {
                            Text(u.lastPathComponent).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Importa") {
                            guard let u = genericInput else { return }
                            model.importGeneric(from: u, name: genericName, license: genericLicense,
                                                attribution: genericAttribution, source: genericSource)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(genericInput == nil || genericName.isEmpty
                                  || genericLicense.isEmpty || genericAttribution.isEmpty)
                    }
                }
                .textFieldStyle(.roundedBorder)
            } else {
                Button("Importa un altro dataset…") { showGenericImport = true }
            }
        }
        .padding(18)
        .glassPanel(.subtle, in: RoundedRectangle(cornerRadius: 16, style: .continuous),
                    interactive: false)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.separator.opacity(0.6)))
    }

    private var installedList: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "DATASET INSTALLATI")
            ForEach(model.installedDatasets) { m in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.displayName).font(.callout)
                        Text("\(m.structureCount) strutture · \(m.license)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Apri") { model.load(dataset: m.id) }
                }
                .padding(10)
                .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }

    private func importProgress(_ fraction: Double, _ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Importazione in corso").font(.headline)
            ProgressView(value: fraction)
            Text(message).font(.callout).foregroundStyle(.secondary)
            Text("Le mesh vengono lette, saldate, orientate e scritte in un pack binario; il database anatomico viene ricostruito da zero.")
                .font(.caption).foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 14))
    }

    private func errorBox(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.corner))
    }

    private func chooseDirectory(allowFiles: Bool = false, completion: @escaping (URL) -> Void) {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = allowFiles
        panel.allowsMultipleSelection = false
        panel.prompt = "Scegli"
        if panel.runModal() == .OK, let url = panel.url { completion(url) }
        #else
        // Su iPhone e iPad la scelta passa dal selettore documenti di sistema.
        pendingPick = Picker(allowFiles: allowFiles, completion: completion)
        #endif
    }
}
