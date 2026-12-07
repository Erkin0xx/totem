import SwiftUI

/// Page réservée pour la V2 (F1 et rugby).
struct SportPage: View {
    @Environment(\.theme) private var theme

    var body: some View {
        PageScaffold(title: "Sport") {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Bientôt")
                        .font(TotemFont.sectionTitle)
                        .foregroundStyle(theme.colors.text)
                    Text("F1 et rugby arriveront dans une prochaine version.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
        }
    }
}
