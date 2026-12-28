import SwiftUI
import AnatomyCore

/// Figura umana da toccare: ogni parte isola il proprio distretto. Il corpo è
/// visto di fronte, come nella vista anteriore, quindi il lato destro del
/// soggetto sta a sinistra di chi guarda.
struct DistrictPicker: View {
    @Bindable var model: AppModel
    var height: CGFloat = 240
    /// Chiamato prima di isolare: su iPhone chiude il pannello, così il
    /// distretto si inquadra a schermo pieno.
    var willPick: () -> Void = {}

    /// Parti della figura in uno spazio di 120 × 250 punti.
    private struct Part: Identifiable {
        let choice: DistrictChoice
        let center: CGPoint
        let size: CGSize
        let corner: CGFloat
        var angle: Double = 0
        var id: String { choice.id }
    }

    private let parts: [Part] = [
        Part(choice: .head, center: CGPoint(x: 60, y: 20), size: CGSize(width: 30, height: 36), corner: 15),
        Part(choice: .neck, center: CGPoint(x: 60, y: 44), size: CGSize(width: 14, height: 12), corner: 3),
        Part(choice: .thorax, center: CGPoint(x: 60, y: 73), size: CGSize(width: 46, height: 44), corner: 11),
        Part(choice: .abdomen, center: CGPoint(x: 60, y: 109), size: CGSize(width: 40, height: 26), corner: 6),
        Part(choice: .pelvis, center: CGPoint(x: 60, y: 133), size: CGSize(width: 46, height: 20), corner: 8),
        Part(choice: .rightUpperLimb, center: CGPoint(x: 23, y: 104), size: CGSize(width: 14, height: 104),
             corner: 7, angle: 7),
        Part(choice: .leftUpperLimb, center: CGPoint(x: 97, y: 104), size: CGSize(width: 14, height: 104),
             corner: 7, angle: -7),
        Part(choice: .rightLowerLimb, center: CGPoint(x: 48, y: 196), size: CGSize(width: 19, height: 104),
             corner: 9),
        Part(choice: .leftLowerLimb, center: CGPoint(x: 72, y: 196), size: CGSize(width: 19, height: 104),
             corner: 9),
    ]

    var body: some View {
        VStack(spacing: 12) {
            figure
            HStack(spacing: 8) {
                chip("Corpo intero", choice: nil)
                chip("Tronco", choice: .trunk)
            }
            Text(model.district.map { "Isolato: \($0.italianName.lowercased())" }
                 ?? "Tocca una parte del corpo per isolarla")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var figure: some View {
        let scale = height / 250
        return ZStack {
            ForEach(parts) { part in
                let selected = isSelected(part.choice)
                Button { toggle(part.choice) } label: {
                    RoundedRectangle(cornerRadius: part.corner * scale, style: .continuous)
                        .fill(selected ? Color.accentColor : Color.primary.opacity(0.13))
                        .overlay(
                            RoundedRectangle(cornerRadius: part.corner * scale, style: .continuous)
                                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.22),
                                              lineWidth: 1)
                        )
                        .frame(width: part.size.width * scale, height: part.size.height * scale)
                        .contentShape(RoundedRectangle(cornerRadius: part.corner * scale))
                }
                .buttonStyle(.plain)
                .rotationEffect(.degrees(part.angle))
                .position(x: part.center.x * scale, y: part.center.y * scale)
                .accessibilityLabel(part.choice.italianName)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(part.choice.italianName)
            }
            // Destra e sinistra del soggetto, non di chi guarda.
            Text("dx").position(x: 14 * scale, y: 168 * scale)
            Text("sx").position(x: 106 * scale, y: 168 * scale)
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.tertiary)
        .frame(width: 120 * scale, height: height)
        .disabled(!model.hasDistricts)
    }

    private func isSelected(_ choice: DistrictChoice) -> Bool {
        guard let current = model.district else { return false }
        // Il tronco intero accende le sue tre parti.
        return current == choice || current.districts.isSuperset(of: choice.districts) && current.side == choice.side
    }

    private func toggle(_ choice: DistrictChoice) {
        willPick()
        model.showDistrict(model.district == choice ? nil : choice)
    }

    private func chip(_ title: String, choice: DistrictChoice?) -> some View {
        let active = model.district == choice
        return Button { willPick(); model.showDistrict(choice) } label: {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(active ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.07)))
                .foregroundStyle(active ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
        .disabled(!model.hasDistricts)
    }
}
