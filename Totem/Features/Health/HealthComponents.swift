import SwiftUI

/// Pas du lundi au dimanche : une barre par jour écoulé, aujourd'hui en couleur principale.
struct HealthWeekBars: View {
    @Environment(\.theme) private var theme
    let days: [HealthDay]
    let time: TimeContext

    var body: some View {
        let peak = max(1, days.compactMap(\.steps).max() ?? 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Weekday.allCases) { weekday in
                let day = days.first { time.weekday(of: $0.date) == weekday }
                let isToday = day != nil && day?.date == days.last?.date
                VStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(isToday ? theme.colors.primary : theme.colors.surface3)
                        .frame(height: max(3, 26 * (day?.steps ?? 0) / peak))
                        .frame(height: 26, alignment: .bottom)
                        .opacity(day == nil ? 0.35 : 1)
                    Text(String(weekday.shortName.prefix(1)))
                        .font(TotemFont.badge)
                        .foregroundStyle(isToday ? theme.colors.text : theme.colors.textMuted)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Relit Santé tant que la carte est vraiment regardée : accueil affiché, app au premier plan, sans
/// Bonne nuit, écran noir, absence ni écran par-dessus. Le service espace lui-même les lectures.
struct HealthRefreshModifier: ViewModifier {
    @Environment(AppServices.self) private var services
    @Environment(\.scenePhase) private var scenePhase
    var page: Page = .home

    private static let poll: Duration = .seconds(60)

    func body(content: Content) -> some View {
        let visible = isVisible
        content.task(id: visible) {
            guard visible else { return }
            let clock = services.environment.clock
            while !Task.isCancelled {
                await services.health.refresh(force: false)
                do {
                    try await clock.sleep(for: Self.poll)
                } catch {
                    return
                }
            }
        }
    }

    private var isVisible: Bool {
        let router = services.router
        return HealthPolicy.shouldRefresh(HealthVisibility(
            isAppActive: scenePhase == .active,
            isPageShown: router.page == page,
            hasCoveringScreen: router.screen != nil,
            isBlackout: router.isBlackout,
            isGoodNight: services.modes.isActive(.goodNight),
            isAbsent: services.supabase.presence.state == .absent,
            isGuest: services.modes.isActive(.guest)
        ))
    }
}

extension View {
    func refreshesHealth(on page: Page = .home) -> some View {
        modifier(HealthRefreshModifier(page: page))
    }
}
