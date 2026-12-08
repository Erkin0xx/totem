import SwiftUI

/// Encart d'accueil : score en direct d'un match suivi, ou séances et matchs du jour. Rien sinon.
/// Un toucher sur toute la carte ouvre la page Sport, sans chevron.
struct HomeSportCard: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        let sport = services.sport
        // Lu pour redessiner au changement de jour : l'encart peut apparaître à minuit.
        let day = sport.currentDay
        let time = services.environment.time
        let now = max(services.environment.clock.now, day)
        if SportAgenda.homeContent(now: now, calendar: sport.data.calendar, games: sport.data.rugbyGames, time: time) != nil {
            TimelineView(.everyMinute) { context in
                if let content = SportAgenda.homeContent(now: context.date, calendar: sport.data.calendar,
                                                         games: sport.data.rugbyGames, time: time) {
                    HomeSportCardBody(content: content, mode: sport.mode, now: context.date,
                                      format: SportFormat(time: time)) {
                        services.router.page = .sport
                    }
                }
            }
        }
    }
}

private struct HomeSportCardBody: View {
    @Environment(\.theme) private var theme
    let content: HomeSportContent
    let mode: ServiceMode
    let now: Date
    let format: SportFormat
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        CardSymbol("sportscourt.fill", label: title, isHeader: false)
                        if case .live = content {
                            // Blanc et non rouge : un match en direct n'a rien de grave, et le rouge `danger`
                            // reste aux pannes et perturbations (deux couleurs sémantiques par écran au plus).
                            Circle()
                                .fill(theme.colors.text)
                                .frame(width: 8, height: 8)
                                .accessibilityHidden(true)
                        }
                        Spacer(minLength: 8)
                        DemoBadgeIfNeeded(mode: mode)
                    }
                    switch content {
                    case .live(let games):
                        ForEach(games.prefix(2)) { game in liveRow(game) }
                    case .today(let events):
                        ForEach(events.prefix(3)) { event in todayRow(event) }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Ouvre la page Sport")
    }

    private var title: String {
        switch content {
        case .live: "Rugby en direct"
        case .today: "Sport aujourd'hui"
        }
    }

    @ViewBuilder
    private func liveRow(_ game: RugbyGame) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(game.home.shortName)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Text(format.score(game))
                    .font(TotemFont.pillValue)
                    .fixedSize()
                Spacer(minLength: 4)
                Text(game.away.shortName)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .font(TotemFont.tileName)
            .foregroundStyle(theme.colors.text)
            if game.status.phase == .live {
                Text(game.status.label)
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func todayRow(_ event: SportEvent) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(format.format.clock(event.start))
                .font(TotemFont.bodyBold.monospacedDigit())
                .foregroundStyle(theme.colors.textMuted)
                .frame(width: 44, alignment: .leading)
            switch event {
            case .f1(let race, let session):
                Text("\(session.kind.label) · \(race.frenchName.replacingOccurrences(of: "Grand Prix", with: "GP"))")
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(session.end <= now ? theme.colors.textMuted : theme.colors.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            case .rugby(let game):
                Text("\(game.home.shortName) – \(game.away.shortName)")
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                if game.status.phase == .finished {
                    Text(format.score(game))
                        .font(TotemFont.bodyBold.monospacedDigit())
                        .foregroundStyle(theme.colors.text)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
