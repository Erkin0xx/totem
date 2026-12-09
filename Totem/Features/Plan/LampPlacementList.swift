import SwiftUI

/// Lampes du pont, à droite du plan en mode placement. Un toucher pose la lampe si elle n'est pas
/// sur le plan, la sélectionne et la fait clignoter pour la reconnaître dans la pièce.
struct LampPlacementList: View {
    @Environment(\.theme) private var theme
    let rows: [LampPlacementRow]
    let selectedId: Light.ID?
    let select: (Light) -> Void

    var body: some View {
        Card(padding: theme.space.cardPaddingCompact) {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                Image(systemName: "lightbulb.2")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .padding(.leading, 4)
                    .accessibilityLabel("Lampes du pont Hue")
                    .accessibilityAddTraits(.isHeader)
                if rows.isEmpty {
                    Text("Aucune lampe")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                } else {
                    // Panneau immobile : la liste peut y défiler sans recalculer le flou.
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(rows) { row in
                                LampPlacementRowView(row: row, isSelected: row.id == selectedId) { select(row.light) }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct LampPlacementRowView: View {
    @Environment(\.theme) private var theme
    let row: LampPlacementRow
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.shape.controlRadius, style: .continuous)
        Button(action: action) {
            HStack(spacing: theme.space.grid) {
                swatch
                Text(row.light.name)
                    .font(isSelected ? TotemFont.bodyStrong : TotemFont.body)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !row.isPlaced {
                    TagCapsule(text: "À placer")
                }
            }
            .padding(.horizontal, theme.space.grid)
            // Ligne de liste : 48 pt (plancher 44), pour que dix lampes tiennent sans ligne coupée au bas du panneau.
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background { if isSelected { shape.fill(theme.materials.control) } }
            .overlay { if isSelected { shape.strokeBorder(theme.colors.primary, lineWidth: 2) } }
            .contentShape(shape)
        }
        .buttonStyle(GlassPressStyle(shape: shape))
        .accessibilityLabel(row.light.name)
        .accessibilityValue(row.isPlaced ? "Sur le plan" : "À placer")
        .accessibilityHint(row.isPlaced ? "Sélectionne la lampe et la fait clignoter"
                                        : "Pose la lampe sur le plan et la fait clignoter")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var swatch: some View {
        if let hex = LampPlacementRules.swatchHex(row.light), let color = Color(hexString: hex) {
            Circle().fill(color).frame(width: 14, height: 14).halo(color)
        } else {
            Circle().strokeBorder(theme.colors.textMuted, lineWidth: 1.5).frame(width: 14, height: 14)
        }
    }
}
