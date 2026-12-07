import SwiftUI

/// Provisoire (socle) : le lot Énergie dessine la courbe de la veille et la comparaison.
struct EnergyDetailView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        PageScaffold(title: "Énergie", mode: services.energy.mode) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Données de la veille.")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
                Button("Fermer") { services.router.dismiss(.energy) }
                    .buttonStyle(SurfaceButtonStyle())
            }
        }
    }
}
