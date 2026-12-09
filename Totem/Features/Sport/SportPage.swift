import SwiftUI

/// Page Sport : prochain événement en grand, puis F1 et rugby côte à côte.
struct SportPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let sport = services.sport
        TimelineView(.everyMinute) { context in
            let now = context.date
            let format = SportFormat(time: services.environment.time)
            PageScaffold(title: "Sport", mode: sport.mode) {
                VStack(alignment: .leading, spacing: theme.space.gutter) {
                    SportHeadlineCard(headline: SportAgenda.headline(now: now, calendar: sport.data.calendar,
                                                                     games: sport.data.rugbyGames),
                                      now: now, format: format)
                    // Un seul défilement pour les deux colonnes, comme la page Quotidien : elles montent ensemble
                    // et finissent toutes deux au-dessus de la poignée du dock.
                    FlatGlassScrollView {
                        HStack(alignment: .top, spacing: theme.space.gutter) {
                            F1Column(sport: sport, now: now, format: format)
                                .frame(maxWidth: .infinity, alignment: .top)
                            RugbyColumn(sport: sport, now: now, format: format)
                                .frame(maxWidth: .infinity, alignment: .top)
                        }
                        .padding(.top, theme.space.iconGap)
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
        .onAppear { Task { await services.sport.wake() } }
        // Les pages du défilement restent chargées : `onAppear` ne revient pas à chaque arrivée.
        .onChange(of: services.router.page) { _, page in
            if page == .sport { Task { await services.sport.wake() } }
        }
    }
}

// MARK: Prochain événement

private struct SportHeadlineCard: View {
    @Environment(\.theme) private var theme
    let headline: SportHeadline?
    let now: Date
    let format: SportFormat

    var body: some View {
        Card {
            HStack(alignment: .center, spacing: theme.space.section) {
                VStack(alignment: .leading, spacing: theme.space.iconGap) {
                    HStack(spacing: theme.space.iconGap) {
                        if isLive { LiveDot() }
                        CardLabel(label)
                    }
                    Text(title)
                        .font(theme.typography.value)
                        .tracking(theme.typography.valueTracking)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(subtitle)
                        .font(theme.typography.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: theme.space.grid)
                trailing
            }
            .frame(minHeight: 96)
        }
        .accessibilityElement(children: .combine)
    }

    private var isLive: Bool {
        switch headline {
        case .rugbyLive, .f1Live: true
        default: false
        }
    }

    private var label: String {
        switch headline {
        case .rugbyLive: "Rugby · en direct"
        case .f1Live(_, let session): "Formule 1 · \(session.kind.label.lowercased()) en cours"
        case .upcoming(.f1(_, let session)): "Prochain : F1 · \(session.kind.label.lowercased())"
        case .upcoming(.rugby(let game)): "Prochain match · \(game.league.displayName)"
        case nil: "Sport"
        }
    }

    private var title: String {
        switch headline {
        case .rugbyLive(let game), .upcoming(.rugby(let game)): "\(game.home.displayName) – \(game.away.displayName)"
        case .f1Live(let race, _), .upcoming(.f1(let race, _)): race.frenchName
        case nil: "Rien de prévu"
        }
    }

    private var subtitle: String {
        switch headline {
        case .rugbyLive(let game):
            let status = game.status.phase == .live ? game.status.label : "Coup d'envoi \(format.format.clock(game.kickoff))"
            return "\(status) · \(game.league.displayName)"
        case .f1Live(let race, _):
            return [race.circuit, race.locality].filter { !$0.isEmpty }.joined(separator: " · ")
        case .upcoming(let event):
            let when = format.when(event.start, now: now)
            if case .f1(let race, _) = event { return "\(when) · \(race.locality)" }
            return when
        case nil:
            return "Aucune séance ni aucun match connu pour l'instant."
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch headline {
        case .rugbyLive(let game):
            Text(format.score(game))
                .font(theme.typography.display)
                .tracking(theme.typography.displayTracking)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
                .fixedSize()
        case .f1Live:
            Text("En cours")
                .font(theme.typography.value)
                .foregroundStyle(theme.colors.danger)
        case .upcoming(let event):
            Text(format.countdown(to: event.start, now: now))
                .font(theme.typography.value)
                .tracking(theme.typography.valueTracking)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
                .fixedSize()
        case nil:
            EmptyView()
        }
    }
}

// MARK: Formule 1

private struct F1Column: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let sport: any SportService
    let now: Date
    let format: SportFormat

    var body: some View {
        let data = sport.data
        VStack(alignment: .leading, spacing: theme.space.gutter) {
            SectionTitle(title: "Formule 1") {
                if case .stale(let message) = sport.f1Status { StatusNote(text: message) }
            }
            if let race = SportAgenda.nextRace(data.calendar, now: now) {
                WeekendCard(race: race, now: now, format: format)
            }
            if let result = data.raceResult {
                SportListCard(title: "Course · \(F1Names.grandPrix(result.raceName))") {
                    ForEach(result.entries.prefix(10), id: \.position) { entry in
                        RankRow(position: entry.positionText, name: entry.driver.familyName,
                                detail: F1Names.team(entry.team),
                                value: F1ResultText.value(entry, leaderLaps: result.leaderLaps))
                    }
                }
            }
            if let qualifying = data.qualifying {
                SportListCard(title: "Qualifications · \(F1Names.grandPrix(qualifying.raceName))") {
                    ForEach(qualifying.entries.prefix(6), id: \.position) { entry in
                        RankRow(position: String(entry.position), name: entry.driver.familyName,
                                detail: F1Names.team(entry.team), value: entry.best ?? "")
                    }
                }
            }
            if let drivers = data.drivers {
                SportListCard(title: "Pilotes · \(drivers.season)") {
                    ForEach(drivers.entries.prefix(10), id: \.position) { entry in
                        RankRow(position: String(entry.position), name: entry.driver.familyName,
                                detail: F1Names.team(entry.team), value: "\(format.points(entry.points)) pts")
                    }
                }
            }
            if let constructors = data.constructors {
                SportListCard(title: "Constructeurs · \(constructors.season)") {
                    ForEach(constructors.entries.prefix(10), id: \.position) { entry in
                        RankRow(position: String(entry.position), name: F1Names.team(entry.name), detail: nil,
                                value: "\(format.points(entry.points)) pts")
                    }
                }
            }
            if let calendar = data.calendar {
                let upcoming = calendar.races.filter { ($0.race?.end ?? .distantPast) > now }
                if !upcoming.isEmpty {
                    SportListCard(title: "Calendrier \(calendar.season)") {
                        ForEach(upcoming) { race in
                            RankRow(position: String(race.round), name: race.frenchName,
                                    detail: race.isSprintWeekend ? "Sprint" : nil,
                                    value: format.format.dayMonth(race.raceStart))
                        }
                    }
                }
            }
            if data.calendar == nil {
                Card {
                    switch sport.f1Status {
                    case .failed(let message):
                        ErrorNote(message: "F1 indisponible. \(message)") {
                            let sport = services.sport
                            Task { await sport.wake() }
                        }
                    default: Skeleton(height: 120)
                    }
                }
            }
        }
    }
}

/// Séances du prochain Grand Prix, à l'heure de Paris.
private struct WeekendCard: View {
    @Environment(\.theme) private var theme
    let race: F1Race
    let now: Date
    let format: SportFormat

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.space.iconGap) {
                CardLabel("Manche \(race.round) · \(race.frenchName)")
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                ForEach(race.sessions, id: \.kind) { session in
                    let done = session.end <= now
                    let live = SportAgenda.isOngoing(session, now: now)
                    HStack(spacing: theme.space.iconGap) {
                        Text(session.kind.label)
                            .font(session.kind == .race ? theme.typography.bodyStrong : theme.typography.body)
                            .foregroundStyle(done ? theme.colors.textMuted : theme.colors.text)
                        if live { LiveDot() }
                        Spacer(minLength: theme.space.iconGap)
                        Text(format.when(session.start, now: now, hasTime: session.hasTime))
                            .font(theme.typography.body.monospacedDigit())
                            .foregroundStyle(done ? theme.colors.textMuted : theme.colors.text)
                    }
                    .lineLimit(1)
                    .frame(minHeight: 32)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: Rugby

private struct RugbyColumn: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let sport: any SportService
    let now: Date
    let format: SportFormat

    var body: some View {
        let data = sport.data
        VStack(alignment: .leading, spacing: theme.space.gutter) {
            SectionTitle(title: "Rugby") {
                switch sport.rugbyStatus {
                case .stale(let message), .failed(let message): StatusNote(text: message)
                default: EmptyView()
                }
            }
            if !sport.isRugbyConfigured {
                Card {
                    VStack(alignment: .leading, spacing: theme.space.grid) {
                        Text("Matchs de rugby à relier")
                            .font(TotemFont.tileName)
                            .foregroundStyle(theme.colors.text)
                        Text("Pour suivre le Stade toulousain et l'UBB, saisis la clé gratuite d'API-Sports dans Réglages, Sport.")
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Ouvrir les Réglages") { services.router.presentSettings(.sport) }
                            .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
                    }
                }
            } else {
                let upcoming = SportAgenda.upcomingGames(data.rugbyGames, now: now, limit: 4)
                if !upcoming.isEmpty {
                    SportListCard(title: "Prochains matchs") {
                        ForEach(upcoming) { game in
                            GameRow(game: game, now: now, format: format)
                        }
                    }
                }
                let results = SportAgenda.recentResults(data.rugbyGames, limit: 4)
                if !results.isEmpty {
                    SportListCard(title: "Derniers résultats") {
                        ForEach(results) { game in
                            GameRow(game: game, now: now, format: format)
                        }
                    }
                }
                if let table = data.table {
                    Top14Card(table: table)
                }
                if data.rugbyGames.isEmpty && data.table == nil {
                    Card {
                        switch sport.rugbyStatus {
                        case .failed(let message): ErrorNote(message: message)
                        case .loaded: Text("Aucun match connu pour l'instant.")
                            .font(TotemFont.body).foregroundStyle(theme.colors.textMuted)
                        default: Skeleton(height: 120)
                        }
                    }
                }
            }
        }
    }
}

private struct GameRow: View {
    @Environment(\.theme) private var theme
    let game: RugbyGame
    let now: Date
    let format: SportFormat

    var body: some View {
        let live = SportAgenda.isLive(game, now: now)
        HStack(spacing: 12) {
            Group {
                if let outcome = format.outcome(game) {
                    OutcomeBadge(outcome: outcome)
                } else if live {
                    LiveDot()
                } else {
                    Color.clear
                }
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(game.home.shortName) – \(game.away.shortName)")
                    .font(TotemFont.tileName)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(detail(live: live))
                    .font(TotemFont.status)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if game.status.phase == .finished || live {
                Text(format.score(game))
                    .font(theme.typography.title.monospacedDigit())
                    .foregroundStyle(theme.colors.text)
                    .fixedSize()
            } else if game.status.phase == .postponed || game.status.phase == .cancelled {
                Text(game.status.label)
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(theme.colors.warning)
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private func detail(live: Bool) -> String {
        let competition = game.league.displayName
        if live { return "\(game.status.phase == .live ? game.status.label : "Coup d'envoi passé") · \(competition)" }
        if game.status.phase == .finished { return "\(format.format.relativeDay(game.kickoff, now: now, short: true)) · \(competition)" }
        return "\(format.when(game.kickoff, now: now)) · \(competition)"
    }
}

private struct Top14Card: View {
    @Environment(\.theme) private var theme
    let table: RugbyTable

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    CardLabel("Top 14")
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("J").frame(width: 30, alignment: .trailing)
                    Text("Diff.").frame(width: 52, alignment: .trailing)
                    Text("Pts").frame(width: 40, alignment: .trailing)
                }
                .font(TotemFont.captionBold)
                .foregroundStyle(theme.colors.textMuted)
                ForEach(table.rows, id: \.team.id) { row in
                    let followed = RugbyFollow.teamIds.contains(row.team.id)
                    HStack(spacing: 8) {
                        Text("\(row.position)")
                            .frame(width: 26, alignment: .trailing)
                            .foregroundStyle(theme.colors.textMuted)
                        Text(row.team.shortName)
                            .fontWeight(followed ? .bold : .regular)
                            .foregroundStyle(followed ? theme.colors.accent : theme.colors.text)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text("\(row.played)").frame(width: 30, alignment: .trailing)
                            .foregroundStyle(theme.colors.textMuted)
                        Text(row.difference > 0 ? "+\(row.difference)" : "\(row.difference)")
                            .frame(width: 52, alignment: .trailing)
                            .foregroundStyle(theme.colors.textMuted)
                        Text("\(row.points)").frame(width: 40, alignment: .trailing)
                            .fontWeight(.semibold)
                            .foregroundStyle(theme.colors.text)
                    }
                    .font(theme.typography.body.monospacedDigit())
                    .frame(minHeight: 32)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
