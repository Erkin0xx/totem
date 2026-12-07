import SwiftUI

/// Provisoire (socle) : consommation de la veille. Le lot Énergie la remplace.
struct HomeEnergyCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let format = FrenchFormat(time: services.environment.time)
        Button {
            services.router.present(.energy)
        } label: {
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        CardLabel("Hier")
                        Spacer()
                        DemoBadgeIfNeeded(mode: services.energy.mode)
                    }
                    if let summary = services.energy.summary {
                        Text("\(format.decimal(summary.day.totalKWh)) kWh")
                            .font(TotemFont.pillValue)
                            .foregroundStyle(theme.colors.text)
                    } else {
                        Text("Données de la veille indisponibles")
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Ouvre le détail de la consommation")
    }
}
