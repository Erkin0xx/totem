import Foundation

/// Une demande à Jolpica ou à API-Sports.
enum SportRequest: Hashable, Sendable {
    /// `season` : « current » ou une année.
    case f1Calendar(season: String)
    case f1Drivers(season: Int)
    case f1Constructors(season: Int)
    case f1Results(season: Int, round: Int)
    case f1Qualifying(season: Int, round: Int)
    case rugbyTeam(teamId: Int, season: Int)
    case rugbyTable(league: Int, season: Int)
    case rugbyGame(id: Int)

    /// Clé de la dernière tentative dans `SportCache.attempts`.
    var key: String {
        switch self {
        case .f1Calendar(let season): "f1.calendar.\(season)"
        case .f1Drivers: "f1.drivers"
        case .f1Constructors: "f1.constructors"
        case .f1Results(let season, let round): "f1.results.\(season).\(round)"
        case .f1Qualifying(let season, let round): "f1.qualifying.\(season).\(round)"
        case .rugbyTeam(let team, _): "rugby.team.\(team)"
        case .rugbyTable(let league, _): "rugby.table.\(league)"
        case .rugbyGame(let id): "rugby.game.\(id)"
        }
    }

    var usesApiSports: Bool {
        switch self {
        case .rugbyTeam, .rugbyTable, .rugbyGame: true
        default: false
        }
    }
}

enum SportFetchPolicy {
    /// Calendriers et classements : une fois par jour.
    static let dailyMaxAge: TimeInterval = 24 * 3600
    /// Écart entre deux tentatives ratées d'une ressource quotidienne.
    static let routineRetryGap: TimeInterval = 2 * 3600
    /// Résultats F1 attendus : nouvel essai toutes les 30 min, pendant deux jours.
    static let resultsRetryGap: TimeInterval = 30 * 60
    static let resultsChaseWindow: TimeInterval = 48 * 3600
    /// Délai avant de chercher les résultats d'une course ou des qualifications.
    static let raceResultsDelay: TimeInterval = 150 * 60
    static let qualifyingResultsDelay: TimeInterval = 90 * 60
    /// Matchs de rugby gardés en cache.
    static let gameRetention: TimeInterval = 60 * 86_400
    /// Fenêtre de direct d'un match de rugby : 80 min de jeu, mi-temps, arrêts et retard.
    static let liveWindow: TimeInterval = 150 * 60
    /// Au-delà, un match pas encore terminé selon l'API est revu toutes les 30 min jusqu'à 4 h.
    static let overrunWindow: TimeInterval = 4 * 3600
    static let overrunInterval: TimeInterval = 30 * 60
    /// Classement du Top 14 relu une fois après un match suivi.
    static let tableAfterMatch: TimeInterval = 2 * 3600
}

/// Compteur d'appels API-Sports du jour UTC, relu avant chaque appel et enregistré avant l'appel :
/// un redémarrage ou deux instances du service ne dépassent pas le quota.
struct ApiSportsLedger: Codable, Equatable, Sendable {
    /// Minuit UTC du jour compté : le quota d'API-Sports se remet à zéro à minuit UTC.
    var day: Date?
    var requests = 0
    /// Consommation annoncée par API-Sports (en-tête ou route `status`), si plus élevée.
    var serverUsed: Int?
    /// Erreur qui ne se règle pas en réessayant le jour même (clé refusée, offre insuffisante).
    var halted: String?
    /// Empreinte de la clé : la changer lève l'arrêt, le budget reste.
    var keyFingerprint: String?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = c.value(.day, default: nil)
        requests = c.value(.requests, default: 0)
        serverUsed = c.value(.serverUsed, default: nil)
        halted = c.value(.halted, default: nil)
        keyFingerprint = c.value(.keyFingerprint, default: nil)
    }

    var used: Int { max(requests, serverUsed ?? 0) }

    /// Nouveau jour UTC : compteurs à zéro. Une horloge qui recule ne rend pas le budget.
    mutating func roll(now: Date, fingerprint: String) {
        let today = ApiSportsBudget.utcDay(now)
        if day.map({ today > $0 }) ?? true {
            day = today
            requests = 0
            serverUsed = nil
            halted = nil
        }
        if keyFingerprint != fingerprint {
            keyFingerprint = fingerprint
            halted = nil
        }
    }

    /// Quota restant annoncé par API-Sports dans `x-ratelimit-requests-remaining`.
    mutating func noteServerRemaining(_ remaining: Int) {
        let used = max(0, ApiSportsBudget.dailyLimit - remaining)
        serverUsed = max(serverUsed ?? 0, used)
    }
}

/// Budget de l'offre gratuite d'API-Sports : 100 requêtes par jour. On s'arrête à 85 pour garder
/// une marge (horloge décalée, appel compté côté serveur mais perdu côté iPad). Les appels
/// quotidiens s'arrêtent plus tôt : le reste est gardé pour le direct.
enum ApiSportsBudget {
    static let dailyLimit = 100
    static let margin = 15
    static var usable: Int { dailyLimit - margin }
    /// Au-delà, plus d'appel de routine (calendriers, classement) ce jour-là.
    static let routineCeiling = 45
    /// Intervalle de base du score en direct.
    static let liveInterval: TimeInterval = 5 * 60

    static func utcDay(_ date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.startOfDay(for: date)
    }

    static func remaining(_ ledger: ApiSportsLedger) -> Int {
        max(0, usable - ledger.used)
    }

    static func allowsRoutine(_ ledger: ApiSportsLedger) -> Bool {
        ledger.halted == nil && ledger.used < routineCeiling
    }

    static func allowsLive(_ ledger: ApiSportsLedger) -> Bool {
        ledger.halted == nil && remaining(ledger) > 0
    }

    /// Intervalle de rafraîchissement du direct : 5 min, allongé pour que le reste du budget
    /// couvre la fin de tous les matchs en cours. Nil si plus rien à dépenser.
    static func liveInterval(remaining: Int, liveGames: Int, windowLeft: TimeInterval) -> TimeInterval? {
        guard remaining > 0, liveGames > 0 else { return nil }
        let callsPerGame = Double(remaining) / Double(liveGames)
        let stretched = max(0, windowLeft) / callsPerGame
        return max(liveInterval, stretched)
    }
}

enum SportFetchPlanner {
    // MARK: Formule 1

    static func f1Requests(now: Date, cache: SportCache, attention: SportAttention) -> [SportRequest] {
        guard attention != .none else { return [] }
        var requests: [SportRequest] = []

        if isStale(cache.calendarFetchedAt, now: now) && retryAllowed(.f1Calendar(season: "current"), cache, now, gap: SportFetchPolicy.routineRetryGap) {
            requests.append(.f1Calendar(season: "current"))
        }
        if let calendar = cache.calendar, let last = calendar.races.last, now > last.raceStart.addingTimeInterval(SportFetchPolicy.raceResultsDelay) {
            let next = SportRequest.f1Calendar(season: String(calendar.season + 1))
            if isStale(cache.nextSeasonCheckedAt, now: now), retryAllowed(next, cache, now, gap: SportFetchPolicy.routineRetryGap) {
                requests.append(next)
            }
        }
        guard attention == .sportPage, let calendar = cache.calendar else { return requests }

        let finishedRace = calendar.races.last { now >= $0.raceStart.addingTimeInterval(SportFetchPolicy.raceResultsDelay) }
        let standingsSeason = finishedRace?.season ?? calendar.season - 1
        let standingsBehind: (Int?) -> Bool = { round in
            guard let finishedRace, let round else { return false }
            return round < finishedRace.round
        }
        let chasingRace = finishedRace.map { now < $0.raceStart.addingTimeInterval(SportFetchPolicy.resultsChaseWindow) } ?? false

        let drivers = SportRequest.f1Drivers(season: standingsSeason)
        let driversBehind = chasingRace && (cache.drivers?.season != standingsSeason || standingsBehind(cache.drivers?.round))
        if (isStale(cache.driversFetchedAt, now: now) && retryAllowed(drivers, cache, now, gap: SportFetchPolicy.routineRetryGap))
            || (driversBehind && retryAllowed(drivers, cache, now, gap: SportFetchPolicy.resultsRetryGap)) {
            requests.append(drivers)
        }
        let constructors = SportRequest.f1Constructors(season: standingsSeason)
        let constructorsBehind = chasingRace && (cache.constructors?.season != standingsSeason || standingsBehind(cache.constructors?.round))
        if (isStale(cache.constructorsFetchedAt, now: now) && retryAllowed(constructors, cache, now, gap: SportFetchPolicy.routineRetryGap))
            || (constructorsBehind && retryAllowed(constructors, cache, now, gap: SportFetchPolicy.resultsRetryGap)) {
            requests.append(constructors)
        }

        if let race = finishedRace, cache.raceResult?.season != race.season || cache.raceResult?.round != race.round {
            let request = SportRequest.f1Results(season: race.season, round: race.round)
            if retryAllowed(request, cache, now, gap: resultsGap(since: race.raceStart, now: now)) {
                requests.append(request)
            }
        }
        let qualified = calendar.races.last { race in
            guard let qualifying = race.qualifying else { return false }
            return now >= qualifying.start.addingTimeInterval(SportFetchPolicy.qualifyingResultsDelay)
        }
        if let race = qualified, let session = race.qualifying,
           cache.qualifying?.season != race.season || cache.qualifying?.round != race.round {
            let request = SportRequest.f1Qualifying(season: race.season, round: race.round)
            if retryAllowed(request, cache, now, gap: resultsGap(since: session.start, now: now)) {
                requests.append(request)
            }
        }
        return requests
    }

    /// 30 min tant que la séance est récente, puis une fois par jour.
    private static func resultsGap(since start: Date, now: Date) -> TimeInterval {
        now < start.addingTimeInterval(SportFetchPolicy.resultsChaseWindow) ? SportFetchPolicy.resultsRetryGap : SportFetchPolicy.dailyMaxAge
    }

    // MARK: Rugby

    /// Matchs suivis à surveiller maintenant, avec la fin de leur fenêtre de direct.
    static func liveCandidates(now: Date, games: [RugbyGame]) -> [(game: RugbyGame, windowEnd: Date, overrun: Bool)] {
        games.compactMap { game in
            guard game.involvesFollowedTeam else { return nil }
            switch game.status.phase {
            case .finished, .cancelled, .postponed: return nil
            case .scheduled, .live, .unknown: break
            }
            let mainEnd = game.kickoff.addingTimeInterval(SportFetchPolicy.liveWindow)
            let overrunEnd = game.kickoff.addingTimeInterval(SportFetchPolicy.overrunWindow)
            if now >= game.kickoff && now < mainEnd { return (game, mainEnd, false) }
            if now >= mainEnd && now < overrunEnd { return (game, overrunEnd, true) }
            return nil
        }
    }

    static func rugbyRequests(now: Date, cache: SportCache, ledger: ApiSportsLedger, attention: SportAttention,
                              time: TimeContext) -> [SportRequest] {
        guard attention != .none else { return [] }
        var requests: [SportRequest] = []

        // Direct d'abord : c'est ce que le budget protège.
        let candidates = liveCandidates(now: now, games: cache.rugbyGames)
        let remaining = ApiSportsBudget.remaining(ledger)
        if ApiSportsBudget.allowsLive(ledger), !candidates.isEmpty {
            var budgetLeft = remaining
            for candidate in candidates where budgetLeft > 0 {
                let interval: TimeInterval
                if candidate.overrun {
                    interval = SportFetchPolicy.overrunInterval
                } else {
                    guard let computed = ApiSportsBudget.liveInterval(
                        remaining: remaining, liveGames: candidates.count,
                        windowLeft: candidate.windowEnd.timeIntervalSince(now)) else { continue }
                    interval = computed
                }
                let request = SportRequest.rugbyGame(id: candidate.game.id)
                if retryAllowed(request, cache, now, gap: interval) {
                    requests.append(request)
                    budgetLeft -= 1
                }
            }
        }

        guard ApiSportsBudget.allowsRoutine(ledger) else { return requests }
        let season = RugbyFollow.season(for: now, time: time)
        for team in RugbyFollow.teamIds {
            let request = SportRequest.rugbyTeam(teamId: team, season: season)
            if isStale(cache.teamsFetchedAt[String(team)], now: now),
               retryAllowed(request, cache, now, gap: SportFetchPolicy.routineRetryGap) {
                requests.append(request)
            }
        }
        if attention == .sportPage {
            let request = SportRequest.rugbyTable(league: RugbyFollow.top14, season: season)
            let due = isStale(cache.tableFetchedAt, now: now) || tableBehindMatch(now: now, cache: cache)
            if due, retryAllowed(request, cache, now, gap: SportFetchPolicy.routineRetryGap) {
                requests.append(request)
            }
        }
        return requests
    }

    /// Un match de Top 14 d'une équipe suivie s'est terminé après la dernière lecture du classement.
    static func tableBehindMatch(now: Date, cache: SportCache) -> Bool {
        guard let fetched = cache.tableFetchedAt else { return true }
        return cache.rugbyGames.contains { game in
            guard game.league.id == RugbyFollow.top14, game.involvesFollowedTeam, game.status.phase == .finished else { return false }
            let settled = game.kickoff.addingTimeInterval(SportFetchPolicy.tableAfterMatch)
            return now >= settled && fetched < settled && now < settled.addingTimeInterval(SportFetchPolicy.dailyMaxAge)
        }
    }

    // MARK: Outils

    static func isStale(_ fetchedAt: Date?, now: Date) -> Bool {
        guard let fetchedAt else { return true }
        // Une horloge qui recule ne bloque pas le rafraîchissement.
        return now.timeIntervalSince(fetchedAt) >= SportFetchPolicy.dailyMaxAge || fetchedAt > now
    }

    static func retryAllowed(_ request: SportRequest, _ cache: SportCache, _ now: Date, gap: TimeInterval) -> Bool {
        guard let last = cache.attempts[request.key], last <= now else { return true }
        return now.timeIntervalSince(last) >= gap
    }
}
