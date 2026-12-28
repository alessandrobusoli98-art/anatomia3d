import SwiftUI
import AnatomyRender

/// Le sei viste canoniche della telecamera: anteriore, posteriore, sinistra,
/// destra, superiore, inferiore.
///
/// Vive in un file suo perché le due impaginazioni la mettono in due posti
/// diversi — in alto a sinistra sulle finestre larghe, sopra la barra dei
/// comandi su iPhone — e un solo punto di definizione evita che le due copie
/// prendano strade diverse.
struct OrientationBar: View {
    @Bindable var model: AppModel

    var body: some View {
        // Il contenitore di vetro fonde le forme più vicine della sua
        // spaziatura: con 4 punti fra i pulsanti e 8 di fusione diventavano
        // un'unica striscia. Qui la fusione resta sotto la distanza.
        GlassGroup(spacing: 2) {
            HStack(spacing: 8) {
                ForEach(OrbitCamera.Preset.allCases, id: \.rawValue) { preset in
                    let active = model.orientationLabel == preset.italianName
                    Text(preset.shortLabel)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .frame(width: 34, height: 30)
                        .contentShape(Capsule())
                        .foregroundStyle(active ? Color.white : Color.primary.opacity(0.85))
                        .glassPanel(active ? .accent : .control, in: Capsule())
                        .onTapGesture { model.apply(preset: preset) }
                        // Tenendo premuto compare in alto che cosa vuol dire la
                        // sigla; al rilascio resta un momento, poi sparisce.
                        .onLongPressGesture(minimumDuration: 0.3, perform: {
                            model.showViewHint(preset)
                        }, onPressingChanged: { pressing in
                            if !pressing { model.hideViewHint(after: 1.2) }
                        })
                        .help(preset.viewTitle)
                        .accessibilityElement()
                        .accessibilityLabel(preset.viewTitle)
                        .accessibilityHint(preset.viewMeaning)
                        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { model.apply(preset: preset) }
                }
            }
            .padding(6)
        }
        .glassPanel(.floating, cornerRadius: 22, interactive: false)
    }
}

extension OrbitCamera.Preset {
    var viewTitle: String {
        switch self {
        case .anterior:  return "Vista anteriore"
        case .posterior: return "Vista posteriore"
        case .left:      return "Vista laterale sinistra"
        case .right:     return "Vista laterale destra"
        case .superior:  return "Vista superiore"
        case .inferior:  return "Vista inferiore"
        }
    }

    var viewMeaning: String {
        switch self {
        case .anterior:  return "Il corpo visto di fronte"
        case .posterior: return "Il corpo visto da dietro"
        case .left:      return "Il corpo visto dal suo fianco sinistro"
        case .right:     return "Il corpo visto dal suo fianco destro"
        case .superior:  return "Il corpo visto dall'alto"
        case .inferior:  return "Il corpo visto dal basso"
        }
    }
}

/// Significato della vista tenuta premuta, in alto al centro dove il pollice
/// non lo copre.
struct ViewHintBanner: View {
    let preset: OrbitCamera.Preset

    var body: some View {
        HStack(spacing: 10) {
            Text(preset.shortLabel)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 34, height: 28)
                .background(Capsule().fill(Color.accentColor))
            VStack(alignment: .leading, spacing: 1) {
                Text(preset.viewTitle).font(.system(size: 14, weight: .semibold))
                Text(preset.viewMeaning).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 8).padding(.trailing, 16).padding(.vertical, 8)
        .glassPanel(.floating, in: Capsule(), interactive: false)
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }
}
