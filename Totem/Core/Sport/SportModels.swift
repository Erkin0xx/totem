import Foundation

// MARK: Formule 1

enum F1SessionKind: String, Codable, Sendable, CaseIterable {
    case firstPractice, secondPractice, thirdPractice, sprintQualifying, sprint, qualifying, race

    var label: String {
        switch self {
        case .firstPractice: "Essais libres 1"
        case .secondPractice: "Essais libres 2"
        case .thirdPractice: "Essais libres 3"
        case .sprintQualifying: "Qualifications sprint"
        case .sprint: "Sprint"
        case .qualifying: "Qualifications"
        case .race: "Course"
        }
    }

    var shortLabel: String {
        switch self {
        case .firstPractice: "EL1"
        case .secondPractice: "EL2"
        case .thirdPractice: "EL3"
        case .sprintQualifying: "Qualif. sprint"
        case .sprint: "Sprint"
        case .qualifying: "Qualifs"
        case .race: "Course"
        }
    }

    /// Durée d'affichage « en cours » : séance réglementaire et marge pour les drapeaux rouges.
    var duration: TimeInterval {
        switch self {
        case .firstPractice, .secondPractice, .thirdPractice: 3600
        case .sprintQualifying: 50 * 60
        case .sprint: 50 * 60
        case .qualifying: 70 * 60
        case .race: 2 * 3600
        }
    }
}

struct F1Session: Codable, Hashable, Sendable {
    var kind: F1SessionKind
    var start: Date
    /// Faux pour les vieilles saisons publiées sans heure : `start` vaut alors minuit UTC.
    var hasTime: Bool = true

    var end: Date { start.addingTimeInterval(kind.duration) }
}

struct F1Race: Codable, Hashable, Sendable, Identifiable {
    var season: Int
    var round: Int
    /// Nom anglais publié par Jolpica, par exemple « Abu Dhabi Grand Prix ».
    var name: String
    var circuit: String
    var locality: String
    var country: String
    /// Toutes les séances du week-end, course comprise, dans l'ordre chronologique.
    var sessions: [F1Session]

    var id: String { "\(season)-\(round)" }

    var race: F1Session? { sessions.first { $0.kind == .race } }
    var qualifying: F1Session? { sessions.first { $0.kind == .qualifying } }
    var raceStart: Date { race?.start ?? sessions.last?.start ?? .distantPast }
    var isSprintWeekend: Bool { sessions.contains { $0.kind == .sprint } }
    var frenchName: String { F1Names.grandPrix(name) }
}

struct F1Calendar: Codable, Hashable, Sendable {
    var season: Int
    var races: [F1Race]
}

struct F1Driver: Codable, Hashable, Sendable {
    var code: String?
    var givenName: String
    var familyName: String
    var number: String?

    var fullName: String { "\(givenName) \(familyName)" }
}

struct F1DriverStanding: Codable, Hashable, Sendable {
    var position: Int
    var points: Double
    var wins: Int
    var driver: F1Driver
    var team: String
}

struct F1ConstructorStanding: Codable, Hashable, Sendable {
    var position: Int
    var points: Double
    var wins: Int
    var name: String
}

struct F1DriverTable: Codable, Hashable, Sendable {
    var season: Int
    var round: Int
    var entries: [F1DriverStanding]
}

struct F1ConstructorTable: Codable, Hashable, Sendable {
    var season: Int
    var round: Int
    var entries: [F1ConstructorStanding]
}

struct F1ResultEntry: Codable, Hashable, Sendable {
    var position: Int
    /// « 1 », ou « R » pour un abandon.
    var positionText: String
    var driver: F1Driver
    var team: String
    var points: Double
    var status: String
    /// Temps du vainqueur ou écart. Jolpica en donne aussi un aux pilotes doublés (écart avec le
    /// pilote devant au même tour) : ne l'afficher que pour `Finished` (voir `F1ResultText`).
    var time: String?
    var laps: Int? = nil
}

struct F1RaceResult: Codable, Hashable, Sendable {
    var season: Int
    var round: Int
    var raceName: String
    var entries: [F1ResultEntry]

    var leaderLaps: Int? { entries.first { $0.position == 1 }?.laps }
}

struct F1QualifyingEntry: Codable, Hashable, Sendable {
    var position: Int
    var driver: F1Driver
    var team: String
    /// Meilleur temps de la dernière partie atteinte (Q3, sinon Q2, sinon Q1).
    var best: String?
}

struct F1QualifyingResult: Codable, Hashable, Sendable {
    var season: Int
    var round: Int
    var raceName: String
    var entries: [F1QualifyingEntry]
}

// MARK: Rugby

enum RugbyPhase: String, Codable, Sendable {
    case scheduled, live, finished, postponed, cancelled, unknown
}

/// Statut API-Sports d'un match, par son code court.
struct RugbyGameStatus: Codable, Hashable, Sendable {
    var short: String
    var long: String

    var phase: RugbyPhase {
        switch short {
        case "NS", "TBD": .scheduled
        case "1H", "HT", "2H", "ET", "BT", "PT", "INTR": .live
        case "FT", "AET", "AP", "AW", "AOT": .finished
        case "POST", "PST", "SUSP": .postponed
        case "CANC", "ABD": .cancelled
        default: .unknown
        }
    }

    var label: String {
        switch short {
        case "NS", "TBD": "À venir"
        case "1H": "1re mi-temps"
        case "HT": "Mi-temps"
        case "2H": "2e mi-temps"
        case "ET": "Prolongation"
        case "BT": "Pause"
        case "PT": "Tirs au but"
        case "INTR": "Interrompu"
        case "FT": "Terminé"
        case "AET": "Après prolongation"
        case "AP": "Après tirs au but"
        case "AW": "Sur tapis vert"
        case "POST", "PST": "Reporté"
        case "SUSP": "Suspendu"
        case "CANC": "Annulé"
        case "ABD": "Abandonné"
        default: long
        }
    }
}

struct RugbyTeamRef: Codable, Hashable, Sendable {
    var id: Int
    var name: String

    var displayName: String { RugbyNames.team(id: id, fallback: name) }
    var shortName: String { RugbyNames.shortTeam(id: id, fallback: name) }
}

struct RugbyLeagueRef: Codable, Hashable, Sendable {
    var id: Int
    var name: String
    var season: Int?

    var displayName: String { RugbyNames.league(id: id, fallback: name) }
}

struct RugbyGame: Codable, Hashable, Sendable, Identifiable {
    var id: Int
    var kickoff: Date
    var status: RugbyGameStatus
    var league: RugbyLeagueRef
    var home: RugbyTeamRef
    var away: RugbyTeamRef
    var homeScore: Int?
    var awayScore: Int?
    var week: String?

    func involves(_ teamId: Int) -> Bool { home.id == teamId || away.id == teamId }
    var involvesFollowedTeam: Bool { RugbyFollow.teamIds.contains { involves($0) } }
}

struct RugbyStandingRow: Codable, Hashable, Sendable {
    var position: Int
    var team: RugbyTeamRef
    var played: Int
    var won: Int
    var drawn: Int
    var lost: Int
    var pointsFor: Int
    var pointsAgainst: Int
    var points: Int
    var form: String?

    var difference: Int { pointsFor - pointsAgainst }
}

struct RugbyTable: Codable, Hashable, Sendable {
    var leagueId: Int
    var season: Int
    var rows: [RugbyStandingRow]
}

/// Équipes et ligue suivies. Identifiants API-Sports relevés dans les réponses `games` et
/// `teams` du Top 14 (saison 2024) : ils sont stables d'une saison à l'autre.
enum RugbyFollow {
    static let toulouse = 107
    static let bordeaux = 96
    static let teamIds = [toulouse, bordeaux]
    static let top14 = 16

    /// Saison API-Sports d'une date : l'année de début (Top 14 2026-2027 = 2026). La coupure se
    /// fait au 1er juillet, entre la finale de juin et les matchs amicaux d'août.
    static func season(for date: Date, time: TimeContext) -> Int {
        let parts = time.calendar.dateComponents([.year, .month], from: date)
        let year = parts.year ?? 2026
        return (parts.month ?? 1) >= 7 ? year : year - 1
    }
}

enum RugbyNames {
    private static let teams: [Int: (full: String, short: String)] = [
        95: ("Aviron bayonnais", "Bayonne"),
        96: ("Union Bordeaux-Bègles", "UBB"),
        98: ("Castres olympique", "Castres"),
        99: ("ASM Clermont", "Clermont"),
        100: ("Stade rochelais", "La Rochelle"),
        101: ("LOU Rugby", "Lyon"),
        102: ("Montpellier", "Montpellier"),
        103: ("RC Toulon", "Toulon"),
        104: ("Racing 92", "Racing 92"),
        105: ("Section paloise", "Pau"),
        106: ("Stade français", "Stade français"),
        107: ("Stade toulousain", "Toulouse"),
        114: ("FC Grenoble", "Grenoble"),
        120: ("USA Perpignan", "Perpignan"),
        123: ("RC Vannes", "Vannes"),
    ]

    private static let leagues: [Int: String] = [
        16: "Top 14",
        17: "Pro D2",
        52: "Challenge Cup",
        54: "Champions Cup",
    ]

    /// Nom français connu, sinon celui de l'API : la réponse `standings` porte parfois un nom
    /// tronqué (« Lousa » pour Toulouse).
    static func team(id: Int, fallback: String) -> String { teams[id]?.full ?? fallback }
    static func shortTeam(id: Int, fallback: String) -> String { teams[id]?.short ?? fallback }
    static func league(id: Int, fallback: String) -> String { leagues[id] ?? fallback }
}

enum F1Names {
    private static let grandsPrix: [String: String] = [
        "Australian": "d'Australie",
        "Chinese": "de Chine",
        "Japanese": "du Japon",
        "Bahrain": "de Bahreïn",
        "Saudi Arabian": "d'Arabie saoudite",
        "Miami": "de Miami",
        "Emilia Romagna": "d'Émilie-Romagne",
        "Monaco": "de Monaco",
        "Spanish": "d'Espagne",
        "Barcelona": "de Barcelone",
        "Canadian": "du Canada",
        "Austrian": "d'Autriche",
        "British": "de Grande-Bretagne",
        "Belgian": "de Belgique",
        "Hungarian": "de Hongrie",
        "Dutch": "des Pays-Bas",
        "Italian": "d'Italie",
        "Madrid": "de Madrid",
        "Azerbaijan": "d'Azerbaïdjan",
        "Singapore": "de Singapour",
        "United States": "des États-Unis",
        "Mexico City": "de Mexico",
        "Brazilian": "du Brésil",
        "São Paulo": "de São Paulo",
        "Las Vegas": "de Las Vegas",
        "Qatar": "du Qatar",
        "Abu Dhabi": "d'Abu Dhabi",
        "French": "de France",
        "Portuguese": "du Portugal",
        "Turkish": "de Turquie",
    ]

    /// « Alpine F1 Team » devient « Alpine ».
    static func team(_ name: String) -> String {
        name.replacingOccurrences(of: " F1 Team", with: "")
    }

    /// « Abu Dhabi Grand Prix » devient « Grand Prix d'Abu Dhabi » ; un nom inconnu, ou suivi d'un
    /// complément (« Bahrain Grand Prix in Malaysia »), reste tel quel.
    static func grandPrix(_ name: String) -> String {
        guard let range = name.range(of: " Grand Prix"), range.upperBound == name.endIndex else { return name }
        let place = String(name[..<range.lowerBound])
        guard let french = grandsPrix[place] else { return name }
        return "Grand Prix \(french)"
    }
}

// MARK: Cache

/// Données sport gardées sur l'iPad : la page s'affiche hors ligne et un redémarrage ne relance
/// pas les appels déjà faits.
struct SportCache: Codable, Equatable, Sendable {
    var calendar: F1Calendar?
    var calendarFetchedAt: Date?
    /// Dernière recherche du calendrier de la saison suivante, une fois la saison finie.
    var nextSeasonCheckedAt: Date?
    var drivers: F1DriverTable?
    var driversFetchedAt: Date?
    var constructors: F1ConstructorTable?
    var constructorsFetchedAt: Date?
    var raceResult: F1RaceResult?
    var qualifying: F1QualifyingResult?
    var rugbyGames: [RugbyGame] = []
    /// Dernier calendrier reçu par équipe, clé : identifiant API-Sports en texte.
    var teamsFetchedAt: [String: Date] = [:]
    var table: RugbyTable?
    var tableFetchedAt: Date?
    /// Dernière tentative par ressource (voir `SportRequest.key`), réussie ou non.
    var attempts: [String: Date] = [:]

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        calendar = c.value(.calendar, default: nil)
        calendarFetchedAt = c.value(.calendarFetchedAt, default: nil)
        nextSeasonCheckedAt = c.value(.nextSeasonCheckedAt, default: nil)
        drivers = c.value(.drivers, default: nil)
        driversFetchedAt = c.value(.driversFetchedAt, default: nil)
        constructors = c.value(.constructors, default: nil)
        constructorsFetchedAt = c.value(.constructorsFetchedAt, default: nil)
        raceResult = c.value(.raceResult, default: nil)
        qualifying = c.value(.qualifying, default: nil)
        rugbyGames = c.value(.rugbyGames, default: [])
        teamsFetchedAt = c.value(.teamsFetchedAt, default: [:])
        table = c.value(.table, default: nil)
        tableFetchedAt = c.value(.tableFetchedAt, default: nil)
        attempts = c.value(.attempts, default: [:])
    }

    /// Fusionne des matchs reçus : un match connu est remplacé, les vieux matchs sont oubliés.
    mutating func merge(_ games: [RugbyGame], now: Date) {
        for game in games {
            if let index = rugbyGames.firstIndex(where: { $0.id == game.id }) {
                rugbyGames[index] = game
            } else {
                rugbyGames.append(game)
            }
        }
        let cutoff = now.addingTimeInterval(-SportFetchPolicy.gameRetention)
        rugbyGames = rugbyGames.filter { $0.kickoff >= cutoff }.sorted { $0.kickoff < $1.kickoff }
    }
}

/// Ce que l'écran montre du sport en ce moment : rien ne s'appelle quand personne ne regarde.
enum SportAttention: Equatable, Sendable {
    case none
    /// Accueil visible : seul ce que montre l'encart (calendriers, score en direct).
    case home
    /// Page Sport visible : tout.
    case sportPage

    /// Ce qu'un passage planifié pour `self` couvre : la page Sport couvre l'accueil.
    func covers(_ other: SportAttention) -> Bool {
        switch (self, other) {
        case (.sportPage, _), (.home, .home), (.home, .none), (.none, .none): true
        default: false
        }
    }

    static func evaluate(page: Page?, hasScreen: Bool, isBlackout: Bool, isGoodNight: Bool, isAbsent: Bool) -> SportAttention {
        guard !hasScreen, !isBlackout, !isGoodNight, !isAbsent else { return .none }
        switch page ?? .home {
        case .home: return .home
        case .sport: return .sportPage
        case .plan, .music, .recipes, .weather, .trips, .life: return .none
        }
    }
}
