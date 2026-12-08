import Foundation

// API-Sports Rugby v1 (https://v1.rugby.api-sports.io), relu le 8 décembre 2026. La page de
// documentation officielle est derrière une protection anti-robots : forme des réponses relevée
// sur les réponses réelles archivées par le SDK fabricatorsltd/api-sports (games, standings,
// teams, leagues, status du Top 14 2024) et sur une réponse réelle sans clé.
// - Authentification : en-tête `x-apisports-key`. Sans clé : 200 ou 403 avec
//   `errors.token`. Les erreurs arrivent dans `errors`, liste vide ou objet `{champ: message}`
//   (`token`, `plan`, `requests`, `rateLimit`), souvent avec un code 200.
// - Offre gratuite : 100 requêtes par jour, remises à zéro à minuit UTC ; en-tête
//   `x-ratelimit-requests-remaining` (jour). La route `status` donne `requests.current` et
//   `requests.limit_day`.
// - `games` : paramètres `id`, `date`, `league`, `season`, `team`, `timezone` ; pas de paramètre
//   « live ». `date` ISO 8601 avec décalage, `timestamp` en secondes Unix, `status.short`
//   (NS, 1H, HT, 2H, ET, BT, PT, AW, POST, CANC, INTR, ABD, FT, AET).
// - `standings` : `league` et `season` ; `response` est une liste de groupes, chacun liste de lignes.
// - Saison : année de début (Top 14 = 16, saison 2024 du 7 septembre 2024 à juin 2025).
//   Identifiants : Stade toulousain 107, Union Bordeaux-Bègles 96.

enum ApiSportsProblem: Equatable, Sendable {
    /// Clé absente, invalide ou compte suspendu.
    case token(String)
    /// L'offre gratuite ne couvre pas la saison ou la route demandée.
    case plan(String)
    /// Quota du jour épuisé côté API-Sports.
    case dailyLimit
    /// Trop de requêtes à la minute.
    case rateLimit
    case other(String)

    init(field: String, message: String) {
        switch field.lowercased() {
        case "token", "access": self = .token(message)
        case "plan", "season": self = .plan(message)
        case "requests": self = .dailyLimit
        case "ratelimit": self = .rateLimit
        default: self = .other(message)
        }
    }

    /// Inutile de réessayer avant un changement de clé ou le lendemain.
    var halts: Bool {
        switch self {
        case .token, .plan, .dailyLimit: true
        case .rateLimit, .other: false
        }
    }

    /// Les matchs et le classement ne demandent que la saison en cours : c'est elle que l'offre refuse.
    static let planMessage = "L'offre gratuite d'API-Sports ne couvre pas la saison en cours. Le rugby est en pause, la F1 continue."

    var message: String {
        switch self {
        case .token: "Clé API-Sports refusée. Vérifier la clé dans Réglages, Sport."
        case .plan: Self.planMessage
        case .dailyLimit: "Quota API-Sports du jour épuisé. Reprise après minuit UTC."
        case .rateLimit: "API-Sports limite les appels à la minute. Nouvel essai plus tard."
        case .other(let text): "API-Sports : \(text)"
        }
    }
}

enum ApiSportsDecodeError: Error, Equatable, Sendable {
    case problem(ApiSportsProblem)
    case unreadable
}

/// Liste vide ou objet de messages. Un champ connu passe avant les autres : la réponse sans clé
/// porte `token` et un code interne `error`.
private struct ApiSportsErrors: Decodable {
    var problem: ApiSportsProblem?

    private static let known = ["token", "access", "plan", "season", "requests", "ratelimit"]

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let object = try? container.decode([String: String].self), !object.isEmpty else {
            problem = nil
            return
        }
        let entries = object.sorted { $0.key < $1.key }
        let chosen = entries.first { Self.known.contains($0.key.lowercased()) } ?? entries[0]
        problem = ApiSportsProblem(field: chosen.key, message: chosen.value)
    }
}

private struct Envelope<Response: Decodable>: Decodable {
    var errors: ApiSportsErrors?
    var response: Response?
}

private struct ProblemOnly: Decodable {
    var errors: ApiSportsErrors?
}

private struct AGame: Decodable {
    struct Status: Decodable { var long: String?; var short: String? }
    struct League: Decodable { var id: Int; var name: String?; var season: Int? }
    struct Team: Decodable { var id: Int; var name: String? }
    struct Teams: Decodable { var home: Team; var away: Team }
    struct Scores: Decodable { var home: Int?; var away: Int? }

    var id: Int
    var date: String?
    var timestamp: Int?
    var week: String?
    var status: Status?
    var league: League
    var teams: Teams
    var scores: Scores?
}

private struct AStanding: Decodable {
    struct Team: Decodable { var id: Int; var name: String? }
    struct League: Decodable { var id: Int; var season: Int? }
    struct Count: Decodable { var total: Int? }
    struct Games: Decodable { var played: Int?; var win: Count?; var draw: Count?; var lose: Count? }
    struct Goals: Decodable {
        var `for`: Int?
        var against: Int?
    }

    var position: Int
    var team: Team
    var league: League
    var games: Games?
    var goals: Goals?
    var points: Int?
    var form: String?
}

private struct AStatus: Decodable {
    struct Requests: Decodable { var current: Int; var limit_day: Int }
    struct Subscription: Decodable { var plan: String?; var active: Bool? }
    var requests: Requests?
    var subscription: Subscription?
}

/// État du compte renvoyé par la route `status`.
struct ApiSportsAccount: Equatable, Sendable {
    var used: Int
    var dailyLimit: Int
    var plan: String?
    var active: Bool
}

enum ApiSportsParser {
    /// Problème signalé dans `errors`, même avec un code 200.
    static func problem(_ data: Data) -> ApiSportsProblem? {
        (try? JSONDecoder().decode(ProblemOnly.self, from: data))?.errors?.problem
    }

    static func games(_ data: Data) throws(ApiSportsDecodeError) -> [RugbyGame] {
        let raw: [AGame] = try decode(data)
        return raw.compactMap(game)
    }

    /// Classement d'une ligue : le premier groupe qui la concerne. Nil si aucune ligne.
    static func standings(_ data: Data, league: Int, season: Int) throws(ApiSportsDecodeError) -> RugbyTable? {
        let groups: [[AStanding]] = try decode(data)
        guard let rows = groups.first(where: { $0.contains { $0.league.id == league } }) ?? groups.first, !rows.isEmpty else {
            return nil
        }
        let mapped = rows.map { row in
            RugbyStandingRow(
                position: row.position,
                team: RugbyTeamRef(id: row.team.id, name: row.team.name ?? ""),
                played: row.games?.played ?? 0,
                won: row.games?.win?.total ?? 0,
                drawn: row.games?.draw?.total ?? 0,
                lost: row.games?.lose?.total ?? 0,
                pointsFor: row.goals?.for ?? 0,
                pointsAgainst: row.goals?.against ?? 0,
                points: row.points ?? 0,
                form: row.form
            )
        }
        return RugbyTable(leagueId: league, season: rows.first?.league.season ?? season,
                          rows: mapped.sorted { $0.position < $1.position })
    }

    static func account(_ data: Data) throws(ApiSportsDecodeError) -> ApiSportsAccount {
        let status: AStatus = try decode(data)
        guard let requests = status.requests else { throw .unreadable }
        return ApiSportsAccount(used: requests.current, dailyLimit: requests.limit_day,
                                plan: status.subscription?.plan, active: status.subscription?.active ?? true)
    }

    private static func decode<Response: Decodable>(_ data: Data) throws(ApiSportsDecodeError) -> Response {
        let envelope: Envelope<Response>
        do {
            envelope = try JSONDecoder().decode(Envelope<Response>.self, from: data)
        } catch {
            if let problem = problem(data) { throw .problem(problem) }
            throw .unreadable
        }
        if let problem = envelope.errors?.problem { throw .problem(problem) }
        guard let response = envelope.response else { throw .unreadable }
        return response
    }

    private static func game(_ raw: AGame) -> RugbyGame? {
        let kickoff: Date
        if let timestamp = raw.timestamp {
            kickoff = Date(timeIntervalSince1970: TimeInterval(timestamp))
        } else if let text = raw.date, let date = ISO8601DateFormatter().date(from: text) {
            kickoff = date
        } else {
            return nil
        }
        return RugbyGame(
            id: raw.id,
            kickoff: kickoff,
            status: RugbyGameStatus(short: raw.status?.short ?? "NS", long: raw.status?.long ?? ""),
            league: RugbyLeagueRef(id: raw.league.id, name: raw.league.name ?? "", season: raw.league.season),
            home: RugbyTeamRef(id: raw.teams.home.id, name: raw.teams.home.name ?? ""),
            away: RugbyTeamRef(id: raw.teams.away.id, name: raw.teams.away.name ?? ""),
            homeScore: raw.scores?.home,
            awayScore: raw.scores?.away,
            week: raw.week
        )
    }
}
