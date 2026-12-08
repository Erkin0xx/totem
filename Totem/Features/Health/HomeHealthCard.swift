import SwiftUI

/// Pas et calories du jour, et la semaine en barres. Données personnelles : rien en mode Invité.
struct HomeHealthCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        if HealthPolicy.isShown(isGuest: services.modes.isActive(.guest)) {
            content
                .refreshesHealth()
        }
    }

    private var content: some View {
        let health = services.health
        return Card(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    CardSymbol("figure.walk", label: "Santé aujourd'hui")
                    Spacer(minLength: 8)
                    DemoBadgeIfNeeded(mode: health.mode)
                }
                if let summary = health.summary, let today = summary.today(now: now, time: time) {
                    values(today)
                    HealthWeekBars(days: summary.days, time: time)
                    Text(weekLine(summary, today: today))
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else {
                    placeholder(health.status)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(health.summary))
    }

    private func values(_ today: HealthDay) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(today.steps.map(HealthFormat.steps) ?? "Pas de pas")
                .font(TotemFont.pillValue)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "fork.knife")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                Text(today.consumedKcal.map(HealthFormat.kcal) ?? "--")
                    .font(TotemFont.bodyBold.monospacedDigit())
                    .foregroundStyle(today.consumedKcal == nil ? theme.colors.textMuted : theme.colors.text)
            }
            .lineLimit(1)
        }
    }

    private var now: Date { services.environment.clock.now }
    private var time: TimeContext { services.environment.time }

    private func weekLine(_ summary: HealthSummary, today: HealthDay) -> String {
        var parts: [String] = []
        if let total = summary.weekTotal(.steps) { parts.append("Semaine \(HealthFormat.steps(total))") }
        if let average = summary.weekAverage(.steps) { parts.append("moy. \(NutritionFormat.grouped(Int(jsRound(average))))/j") }
        if let active = today.activeKcal { parts.append("\(HealthFormat.kcal(active)) actives") }
        return parts.isEmpty ? "Rien dans Santé cette semaine" : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func placeholder(_ status: FetchStatus) -> some View {
        switch status {
        case .failed(let message), .stale(let message):
            Text(message)
                .font(TotemFont.caption)
                .foregroundStyle(theme.colors.textMuted)
                .lineLimit(2)
        case .idle, .loading, .loaded:
            Skeleton(height: 30)
            Skeleton(height: 14)
        }
    }

    private func spoken(_ summary: HealthSummary?) -> String {
        guard let today = summary?.today(now: now, time: time) else { return "Santé : chargement" }
        var parts = ["Santé aujourd'hui"]
        if let steps = today.steps { parts.append("\(Int(jsRound(steps))) pas") }
        if let kcal = today.consumedKcal { parts.append("\(Int(jsRound(kcal))) kilocalories consommées") }
        if let active = today.activeKcal { parts.append("\(Int(jsRound(active))) kilocalories actives") }
        if let week = summary?.weekTotal(.steps) { parts.append("\(Int(jsRound(week))) pas cette semaine") }
        return parts.joined(separator: ", ")
    }
}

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
