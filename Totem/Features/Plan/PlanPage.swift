import SwiftUI

/// Provisoire (socle) : le lot Hue dessine le plan et le mode « Placer les lampes ».
struct PlanPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        PageScaffold(title: "Plan", mode: services.hue.mode) {
            Card {
                Text("Le plan de l'appartement arrive avec le lot Hue.")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
            }
        }
    }
}
