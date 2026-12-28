import SwiftUI
import AnatomyCore

/// Linguaggio visivo dell'app: pochi colori, materiali nativi, tipografia di sistema.
enum Theme {
    static let panelPadding: CGFloat = 14
    static let corner: CGFloat = 10

    static func color(_ system: AnatomySystem) -> Color {
        let c = system.baseColor
        return Color(.sRGB, red: Double(c.0), green: Double(c.1), blue: Double(c.2), opacity: 1)
    }

    static let monoDigits = Font.system(.caption, design: .monospaced).monospacedDigit()
}

/// Etichetta di un campo della scheda anatomica, con provenienza del contenuto.
struct FieldRow: View {
    let label: String
    let value: String?
    var source: FieldSource? = nil
    var mono = false

    var body: some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(label.uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .tracking(0.6)
                    if let source {
                        Text(source.badge)
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(source.tint.opacity(0.16), in: Capsule())
                            .foregroundStyle(source.tint)
                            .help(source.explanation)
                    }
                }
                Text(value)
                    .font(mono ? .system(.callout, design: .monospaced) : .callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension FieldSource {
    /// Etichetta accanto al campo: dice da dove viene il testo.
    var badge: String {
        switch self {
        case .curated:       return "scheda"
        case .dataset:       return "dataset"
        case .wikidata:      return "Wikidata"
        case .derived:       return "composto"
        case .reconstructed: return "ricostruzione"
        }
    }

    var tint: Color {
        switch self {
        case .curated:       return .accentColor
        case .dataset:       return .secondary
        case .wikidata:      return .teal
        case .derived:       return .secondary
        case .reconstructed: return .orange
        }
    }

    var explanation: String {
        switch self {
        case .curated:       return "Scheda redazionale verificata"
        case .dataset:       return "Dato del dataset di origine"
        case .wikidata:      return "Etichetta italiana di Wikidata (CC0), collegata attraverso l'identificativo FMA"
        case .derived:       return "Composto per regola da altri dati dell'atlante, per esempio un nome con il lato aggiunto"
        case .reconstructed: return "Ricostruzione, non un'osservazione del dataset"
        }
    }
}

/// Riga "informazione assente": dichiara la mancanza invece di lasciare un vuoto.
struct MissingRow: View {
    let label: String
    var body: some View {
        HStack(spacing: 6) {
            Text(label.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .tracking(0.6)
            Text("non presente nei dati")
                .font(.system(size: 10))
                .foregroundStyle(.quaternary)
        }
    }
}

struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .tracking(0.3)
    }
}

/// Pastiglia con il colore del sistema anatomico.
struct SystemChip: View {
    let system: AnatomySystem
    var count: Int? = nil
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(Theme.color(system)).frame(width: 7, height: 7)
            Text(system.italianName).font(.caption)
            if let count {
                Text("\(count)").font(Theme.monoDigits).foregroundStyle(.tertiary)
            }
        }
    }
}

/// Grafica dell'applicazione: l'icona è inclusa nel bundle e riusata
/// nell'interfaccia dove l'app si presenta.
enum Brand {
    /// Il blu dell'icona, campionato dall'artwork: #2F7DD2.
    static let accent = Color(red: 0.186, green: 0.492, blue: 0.825)
    /// Il gradiente del marchio, dal blu chiaro in alto al blu profondo in basso.
    static let accentGradient = LinearGradient(
        colors: [Color(red: 0.233, green: 0.582, blue: 0.913),
                 Color(red: 0.144, green: 0.449, blue: 0.779)],
        startPoint: .top, endPoint: .bottom)

    static let icon: Image? = {
        guard let url = Bundle.module.url(forResource: "AppIcon", withExtension: "png") else { return nil }
        return Platform.image(contentsOf: url)
    }()

    /// Marchio dell'app con dimensione e ombra coerenti.
    @ViewBuilder
    static func mark(size: CGFloat, shadow: Bool = true) -> some View {
        if let icon {
            // L'artwork riempie tutto il quadrato: gli angoli li arrotonda qui
            // la vista, con lo stesso raggio che usano i sistemi Apple.
            icon.resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
                .shadow(color: .black.opacity(shadow ? 0.22 : 0), radius: size * 0.06,
                        y: size * 0.025)
        } else {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(Color.accentColor.gradient)
                .frame(width: size, height: size)
                .overlay(Image(systemName: "figure.stand").font(.system(size: size * 0.45))
                    .foregroundStyle(.white))
        }
    }
}

/// Il simbolo con cui la barra dei preset disegna ciascuna vista.
extension SystemPreset {
    public var symbol: String {
            switch self {
            case .superficie:  return "hand.raised.fill"
            case .muscolare:   return "figure.arms.open"
            case .scheletrico: return "figure.stand"
            case .vascolare:   return "heart.fill"
            case .nervoso:     return "brain.head.profile"
            case .viscerale:   return "lungs.fill"
            case .completo:    return "square.stack.3d.up.fill"
            }
        }
}
