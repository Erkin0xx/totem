import Foundation

enum OutingCategory: String, Codable, Sendable, CaseIterable {
    case concert, show, cinema, exhibition, visit, family, other

    var label: String {
        switch self {
        case .concert: "Concert"
        case .show: "Spectacle"
        case .cinema: "Cinéma"
        case .exhibition: "Exposition"
        case .visit: "Visite"
        case .family: "En famille"
        case .other: "Sortie"
        }
    }

    var systemImage: String {
        switch self {
        case .concert: "music.note"
        case .show: "theatermasks"
        case .cinema: "film"
        case .exhibition: "photo.artframe"
        case .visit: "figure.walk"
        case .family: "figure.2.and.child.holdinghands"
        case .other: "star"
        }
    }
}

struct OutingSession: Codable, Hashable, Sendable {
    var start: Date
    var end: Date
}

/// Événement de l'agenda public, réduit à ce que Totem affiche.
struct OutingEvent: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var summary: String?
    var place: String?
    var city: String?
    /// Conditions d'accès en clair : « Entrée libre », « De 12.5 € à 27.5 € ».
    var conditions: String?
    var keywords: [String] = []
    /// Séances ; pour une longue exposition, seules celles du week-end sont gardées en cache.
    var sessions: [OutingSession] = []
    /// Nombre de séances publiées, avant réduction au week-end.
    var sessionCount = 0
    var firstStart: Date?
    var lastEnd: Date?
    var url: URL?
    var agenda: String?
    var ageMin: Int?
    var ageMax: Int?
    /// OpenAgenda : 1 programmé, 2 reprogrammé, 3 déplacé en ligne, 4 reporté, 5 complet, 6 annulé.
    var statusId: Int?
    var isOnline = false

    init(id: String, title: String, summary: String? = nil, place: String? = nil, city: String? = nil,
         conditions: String? = nil, keywords: [String] = [], sessions: [OutingSession] = [], sessionCount: Int? = nil,
         firstStart: Date? = nil, lastEnd: Date? = nil, url: URL? = nil, agenda: String? = nil,
         ageMin: Int? = nil, ageMax: Int? = nil, statusId: Int? = 1, isOnline: Bool = false) {
        self.id = id
        self.title = title
        self.summary = summary
        self.place = place
        self.city = city
        self.conditions = conditions
        self.keywords = keywords
        self.sessions = sessions
        self.sessionCount = sessionCount ?? sessions.count
        self.firstStart = firstStart ?? sessions.map(\.start).min()
        self.lastEnd = lastEnd ?? sessions.map(\.end).max()
        self.url = url
        self.agenda = agenda
        self.ageMin = ageMin
        self.ageMax = ageMax
        self.statusId = statusId
        self.isOnline = isOnline
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        summary = c.value(.summary, default: nil)
        place = c.value(.place, default: nil)
        city = c.value(.city, default: nil)
        conditions = c.value(.conditions, default: nil)
        keywords = c.value(.keywords, default: [])
        sessions = c.lossyArray(.sessions)
        sessionCount = c.value(.sessionCount, default: sessions.count)
        firstStart = c.value(.firstStart, default: nil)
        lastEnd = c.value(.lastEnd, default: nil)
        url = c.value(.url, default: nil)
        agenda = c.value(.agenda, default: nil)
        ageMin = c.value(.ageMin, default: nil)
        ageMax = c.value(.ageMax, default: nil)
        statusId = c.value(.statusId, default: nil)
        isOnline = c.value(.isOnline, default: false)
    }
}

/// Le week-end qui vient : du vendredi 18 h au lundi 0 h, heure de Paris.
struct WeekendWindow: Codable, Hashable, Sendable {
    var start: Date
    var end: Date
    /// Jour du vendredi, « 2026-12-11 ».
    var key: String
}

/// Événement retenu pour la carte.
struct OutingPick: Identifiable, Hashable, Sendable {
    var event: OutingEvent
    var category: OutingCategory
    /// nil : conditions non publiées.
    var isFree: Bool?
    /// Séances restantes du week-end.
    var sessions: [OutingSession]
    /// Longue période (exposition, jeu de piste) plutôt qu'une séance précise.
    var isOngoing: Bool
    var score: Double

    var id: String { event.id }
}

enum OutingFilter: String, CaseIterable, Identifiable, Sendable {
    case all, free, music, stage, exhibitions, family

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "Tout"
        case .free: "Gratuit"
        case .music: "Concerts"
        case .stage: "Scène et ciné"
        case .exhibitions: "Expos et visites"
        case .family: "En famille"
        }
    }
}

/// Cache des sorties (`outings-cache`).
struct OutingCache: Codable, Equatable, Sendable {
    var windowKey: String?
    var events: [OutingEvent] = []
    var fetchedAt: Date?
    var lastAttempt: Date?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        windowKey = c.value(.windowKey, default: nil)
        events = c.lossyArray(.events)
        fetchedAt = c.value(.fetchedAt, default: nil)
        lastAttempt = c.value(.lastAttempt, default: nil)
    }
}
