import SwiftUI

/// Page Trajets (V2) : métro Tisséo et carte du trafic.
struct TripsPage: View {
    @Environment(\.theme) private var theme

    var body: some View {
        PageScaffold(title: "Trajets") {
            Card {
                Text("Métro et trafic arrivent avec le lot Trajets.")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
            }
        }
    }
}
