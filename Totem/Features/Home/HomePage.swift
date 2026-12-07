import SwiftUI

/// Dimensions de l'accueil, calées sur l'iPad 1024 x 768 pt.
enum HomeLayout {
    static let rightColumnWidth: CGFloat = 340
    static let chromeHeight: CGFloat = 60
}

/// Accueil : la mise en page appartient au socle, chaque carte à son domaine.
struct HomePage: View {
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: theme.space.column) {
            VStack(alignment: .leading, spacing: theme.space.section) {
                HomeHeader()
                HomeMessagesBanner()
                HomeLightsSection()
                HomeAgendaCard()
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            VStack(spacing: 16) {
                Color.clear.frame(height: HomeLayout.chromeHeight - 16)
                HomeMusicCard()
                HomeBinCard()
                HomeBirthdaysCard()
                HomeEnergyCard()
                HomeWazeCard()
                Spacer(minLength: 0)
            }
            .frame(width: HomeLayout.rightColumnWidth)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, theme.space.screen)
        .padding(.top, 20)
        .padding(.bottom, 36)
    }
}

/// Date et heure, lisibles à 2 m, puis les pastilles météo.
struct HomeHeader: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            TimelineView(.everyMinute) { context in
                let format = FrenchFormat(time: services.environment.time)
                VStack(alignment: .leading, spacing: 0) {
                    Text(format.longDate(context.date))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.colors.textMuted)
                    Text(format.clock(context.date))
                        .font(TotemFont.clock)
                        .tracking(-2)
                        .foregroundStyle(theme.colors.text)
                        .accessibilityLabel("Il est \(format.clock(context.date))")
                }
            }
            Spacer(minLength: 8)
            HomeWeatherPills()
        }
    }
}
