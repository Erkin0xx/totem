import Foundation

/// Un rendez-vous sportif : une séance de F1 ou un match suivi.
enum SportEvent: Hashable, Sendable, Identifiable {
    case f1(race: F1Race, session: F1Session)
    case rugby(RugbyGame)

    var start: Date {
        switch self {
        case .f1(_, let session): session.start
        case .rugby(let game): game.kickoff
        }
    }

    var id: String {
        switch self {
        case .f1(let race, let session): "f1-\(race.id)-\(session.kind.rawValue)"
        case .rugby(let game): "rugby-\(game.id)"
        }
    }
}

/// Ce que montre le haut de la page Sport.
enum SportHeadline: Hashable, Sendable {
    case rugbyLive(RugbyGame)
    case f1Live(race: F1Race, session: F1Session)
    case upcoming(SportEvent)
}

/// Contenu de l'encart d'accueil, ou rien.
enum HomeSportContent: Hashable, Sendable {
    /// Matchs suivis en cours : score en grand.
    case live([RugbyGame])
    /// Séances et matchs du jour, terminés compris.
    case today([SportEvent])
}

enum SportAgenda {
    /// En cours pour l'affichage : l'API dit « en jeu », ou le coup d'envoi est passé depuis moins
    /// de la fenêtre de direct sans nouvelle de l'API (score pas encore relu).
    static func isLive(_ game: RugbyGame, now: Date) -> Bool {
        switch game.status.phase {
        case .live: return now < game.kickoff.addingTimeInterval(SportFetchPolicy.overrunWindow)
        case .scheduled, .unknown:
            return now >= game.kickoff && now < game.kickoff.addingTimeInterval(SportFetchPolicy.liveWindow)
        case .finished, .cancelled, .postponed: return false
        }
    }

    static func isOngoing(_ session: F1Session, now: Date) -> Bool {
        session.hasTime && now >= session.start && now < session.end
    }

    /// Matchs des équipes suivies, sans doublon (Toulouse contre l'UBB apparaît pour les deux).
    static func followedGames(_ games: [RugbyGame]) -> [RugbyGame] {
        var seen = Set<Int>()
        return games
            .filter { $0.involvesFollowedTeam && seen.insert($0.id).inserted }
            .sorted { $0.kickoff < $1.kickoff }
    }

    static func upcomingGames(_ games: [RugbyGame], now: Date, limit: Int) -> [RugbyGame] {
        Array(followedGames(games).filter { game in
            switch game.status.phase {
            case .finished, .cancelled: return false
            case .postponed: return game.kickoff > now
            case .scheduled, .live, .unknown: return game.kickoff > now || isLive(game, now: now)
            }
        }.prefix(limit))
    }

    static func recentResults(_ games: [RugbyGame], limit: Int) -> [RugbyGame] {
        Array(followedGames(games).filter { $0.status.phase == .finished }.reversed().prefix(limit))
    }

    /// Prochain Grand Prix : le premier dont la course n'est pas finie.
    static func nextRace(_ calendar: F1Calendar?, now: Date) -> F1Race? {
        calendar?.races.first { race in
            guard let session = race.race else { return false }
            return now < session.end
        }
    }

    static func headline(now: Date, calendar: F1Calendar?, games: [RugbyGame]) -> SportHeadline? {
        let followed = followedGames(games)
        if let live = followed.first(where: { isLive($0, now: now) }) {
            return .rugbyLive(live)
        }
        let sessions = calendar?.races.flatMap { race in race.sessions.map { (race, $0) } } ?? []
        if let (race, session) = sessions.first(where: { isOngoing($0.1, now: now) }) {
            return .f1Live(race: race, session: session)
        }
        var upcoming: [SportEvent] = sessions.filter { $0.1.start > now }.map { .f1(race: $0.0, session: $0.1) }
        upcoming += followed.filter { $0.kickoff > now && $0.status.phase != .cancelled && $0.status.phase != .postponed }
            .map { .rugby($0) }
        return upcoming.min { $0.start < $1.start }.map { .upcoming($0) }
    }

    /// L'encart n'apparaît que pour un match en direct, ou une séance ou un match aujourd'hui.
    static func homeContent(now: Date, calendar: F1Calendar?, games: [RugbyGame], time: TimeContext) -> HomeSportContent? {
        let followed = followedGames(games)
        let live = followed.filter { isLive($0, now: now) }
        if !live.isEmpty { return .live(live) }
        var today: [SportEvent] = followed
            .filter { time.isSameDay($0.kickoff, now) && $0.status.phase != .cancelled && $0.status.phase != .postponed }
            .map { .rugby($0) }
        for race in calendar?.races ?? [] {
            for session in race.sessions where session.hasTime && time.isSameDay(session.start, now) {
                today.append(.f1(race: race, session: session))
            }
        }
        guard !today.isEmpty else { return nil }
        return .today(today.sorted { $0.start < $1.start })
    }
}

/// Textes de la page Sport.
struct SportFormat: Sendable {
    let time: TimeContext
    var format: FrenchFormat { FrenchFormat(time: time) }

    /// « dans 3 j 4 h », « dans 5 h 12 », « dans 12 min », « imminent ».
    func countdown(to date: Date, now: Date) -> String {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.down))
        guard minutes >= 1 else { return "imminent" }
        let days = minutes / 1440
        let hours = (minutes % 1440) / 60
        let rest = minutes % 60
        if days >= 1 { return hours > 0 ? "dans \(days) j \(hours) h" : "dans \(days) j" }
        if hours >= 1 { return rest > 0 ? "dans \(hours) h \(String(format: "%02d", rest))" : "dans \(hours) h" }
        return "dans \(rest) min"
    }

    /// « Sam. 13 · 14:00 », « Aujourd'hui · 21:05 » ; sans heure connue, le jour seul.
    func when(_ date: Date, now: Date, hasTime: Bool = true) -> String {
        let day = format.relativeDay(date, now: now, short: true)
        return hasTime ? "\(day) · \(format.clock(date))" : day
    }

    /// « 24 – 17 », ou « – » sans score.
    func score(_ game: RugbyGame) -> String {
        guard let home = game.homeScore, let away = game.awayScore else { return "–" }
        return "\(home) – \(away)"
    }

    func points(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : format.decimal(value, fractionDigits: 1)
    }

    /// Victoire, défaite ou nul du point de vue de l'équipe suivie.
    func outcome(_ game: RugbyGame) -> RugbyOutcome? {
        guard game.status.phase == .finished, let home = game.homeScore, let away = game.awayScore else { return nil }
        let followedHome = RugbyFollow.teamIds.contains(game.home.id)
        let followedAway = RugbyFollow.teamIds.contains(game.away.id)
        guard followedHome != followedAway else { return nil }
        let ours = followedHome ? home : away
        let theirs = followedHome ? away : home
        return ours > theirs ? .win : (ours < theirs ? .loss : .draw)
    }
}

enum RugbyOutcome: Sendable {
    case win, loss, draw

    var letter: String {
        switch self {
        case .win: "V"
        case .loss: "D"
        case .draw: "N"
        }
    }
}
