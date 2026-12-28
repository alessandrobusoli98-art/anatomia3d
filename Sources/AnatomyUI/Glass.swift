import SwiftUI

/// Livello vetro dell'interfaccia.
///
/// Su macOS 26 e successivi usa il materiale Liquid Glass del sistema, con
/// rifrazione, riflessi sui bordi e reazione al puntatore. Sulle versioni
/// precedenti ricade sui materiali tradizionali, mantenendo la stessa forma e
/// gli stessi margini: il codice delle viste resta uno solo.
enum GlassStyle {
    case floating          // pannelli sospesi sopra il visualizzatore 3D
    case control           // singoli comandi
    case accent            // elemento attivo, con tinta
    case subtle            // sfondi di sezione
}

private struct GlassBackground<S: InsettableShape>: ViewModifier {
    let style: GlassStyle
    let shape: S
    var interactive: Bool = true

    func body(content: Content) -> some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            switch style {
            case .accent:
                content.glassEffect(
                    interactive ? .regular.tint(.accentColor.opacity(0.65)).interactive()
                                : .regular.tint(.accentColor.opacity(0.65)),
                    in: shape)
            case .subtle:
                content.glassEffect(.clear, in: shape)
            case .floating, .control:
                content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            }
        } else {
            content
                .background(fallbackMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.08), lineWidth: 0.5))
        }
    }

    private var fallbackMaterial: Material {
        switch style {
        case .floating: return .regularMaterial
        case .control:  return .thinMaterial
        case .accent:   return .ultraThinMaterial
        case .subtle:   return .ultraThinMaterial
        }
    }
}

extension View {
    /// Applica il materiale vetro nella forma indicata.
    func glassPanel<S: InsettableShape>(_ style: GlassStyle = .floating, in shape: S,
                                        interactive: Bool = true) -> some View {
        modifier(GlassBackground(style: style, shape: shape, interactive: interactive))
    }

    func glassPanel(_ style: GlassStyle = .floating, cornerRadius: CGFloat = 12,
                    interactive: Bool = true) -> some View {
        glassPanel(style, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                   interactive: interactive)
    }

    func glassCapsule(_ style: GlassStyle = .floating, interactive: Bool = true) -> some View {
        glassPanel(style, in: Capsule(), interactive: interactive)
    }

    /// Stile dei pulsanti: Liquid Glass dove disponibile.
    @ViewBuilder
    func glassButtonStyle(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            if prominent { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.glass) }
        } else {
            if prominent { self.buttonStyle(.borderedProminent) } else { self.buttonStyle(.bordered) }
        }
    }
}

/// Raggruppa elementi di vetro vicini perché si fondano fra loro invece di
/// sovrapporsi, come fanno i comandi di sistema.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}
