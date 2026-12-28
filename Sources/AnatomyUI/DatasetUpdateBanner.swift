import SwiftUI
import AnatomyCore

/// Avviso di un atlante più recente nel catalogo, con l'avanzamento mentre si
/// scarica. L'atlante attuale resta aperto fino alla fine: segnalibri, note e
/// viste salvate passano nel nuovo.
struct DatasetUpdateBanner: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(Color.accentColor)
            if let stage = model.downloadStage {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title(stage)).font(.system(size: 13, weight: .semibold))
                    ProgressView(value: stage.fraction).frame(width: 180)
                }
                if case .failed = stage {
                    Button("Riprova") { model.installDatasetUpdate() }
                        .buttonStyle(.borderless)
                }
            } else if let entry = model.datasetUpdate {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Atlante aggiornato disponibile").font(.system(size: 13, weight: .semibold))
                    Text("\(entry.structureCount) strutture · \(megabytes(entry.archiveBytes))")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Button("Aggiorna") { model.installDatasetUpdate() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button {
                    model.datasetUpdateDismissed = true
                } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Più tardi")
            }
        }
        .padding(.leading, 12).padding(.trailing, 14).padding(.vertical, 8)
        .glassPanel(.floating, in: Capsule(), interactive: false)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private func title(_ stage: DatasetDownload.Stage) -> String {
        switch stage {
        case .preparing, .downloading: return "Scarico l'atlante aggiornato…"
        case .verifying: return "Verifico l'archivio…"
        case .installing, .done: return "Installo…"
        case .failed: return "Aggiornamento non riuscito"
        }
    }

    private func megabytes(_ bytes: Int64) -> String {
        "\(Int((Double(bytes) / 1_048_576).rounded())) MB"
    }
}

/// Avviso di una versione più recente dell'app per Mac nel catalogo. Su iPhone
/// e iPad gli aggiornamenti passano dall'App Store e l'avviso non compare.
struct AppUpdateBanner: View {
    @Bindable var model: AppModel
    let release: DatasetCatalog.AppRelease
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.app.fill")
                .font(.system(size: 18))
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text("Anatomy 3D Pro \(release.version) disponibile").font(.system(size: 13, weight: .semibold))
                if !release.notes.isEmpty {
                    Text(release.notes).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Button("Scarica") {
                if let url = URL(string: "https://anatomia3d.app/download") { openURL(url) }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            Button {
                model.appUpdateDismissed = true
            } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Più tardi")
        }
        .padding(.leading, 12).padding(.trailing, 14).padding(.vertical, 8)
        .frame(maxWidth: 520)
        .glassPanel(.floating, in: Capsule(), interactive: false)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}
