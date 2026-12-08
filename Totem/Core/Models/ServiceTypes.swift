import Foundation

enum ServiceDomain: String, CaseIterable, Codable, Sendable, Identifiable {
    case hue, music, airplay, weather, calendar, contacts, holidays, supabase, energy, notifications, device, signing, trips, sport, health
    case sites
    case schoolHolidays
    case outings
    case homeKit

    var id: String { rawValue }

    var label: String {
        switch self {
        case .hue: "Lumières Hue"
        case .music: "Musique"
        case .airplay: "AirPlay"
        case .weather: "Météo"
        case .calendar: "Agenda"
        case .contacts: "Contacts"
        case .holidays: "Jours fériés"
        case .supabase: "Supabase"
        case .energy: "Énergie"
        case .notifications: "Notifications"
        case .device: "Appareil"
        case .signing: "Signature"
        case .trips: "Trajets"
        case .sport: "Sport"
        case .sites: "État des sites"
        case .schoolHolidays: "Vacances scolaires"
        case .outings: "Sorties du week-end"
        case .health: "Santé"
        case .homeKit: "Maison connectée"
        }
    }
}

/// Source des données d'un service : réelle ou démonstration.
enum ServiceMode: String, Codable, Sendable, CaseIterable {
    case live, demo

    var label: String {
        switch self {
        case .live: "Réel"
        case .demo: "Démo"
        }
    }
}

enum ServiceHealth: Equatable, Sendable {
    case ok
    case loading
    case notConfigured(String)
    case degraded(String)
    case unavailable(String)

    var message: String? {
        switch self {
        case .ok, .loading: nil
        case .notConfigured(let text), .degraded(let text), .unavailable(let text): text
        }
    }

    var summary: String {
        switch self {
        case .ok: "Fonctionne"
        case .loading: "Chargement"
        case .notConfigured: "À configurer"
        case .degraded: "Partiel"
        case .unavailable: "Indisponible"
        }
    }
}

/// Socle commun des services : chacun dit s'il tourne en démo et s'il va bien.
@MainActor
protocol TotemService: AnyObject {
    var mode: ServiceMode { get }
    var health: ServiceHealth { get }
}

enum FetchStatus: Equatable, Sendable {
    case idle
    case loading
    case loaded
    /// Dernière valeur connue servie après un échec.
    case stale(String)
    case failed(String)
}
