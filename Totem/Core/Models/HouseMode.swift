import Foundation

/// Modes de la maison, déclenchables depuis l'UI, les automatisations et les commandes de Claude.
enum HouseMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case cinema = "cinema"
    case goodNight = "bonne-nuit"
    case guest = "invite"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cinema: "Cinéma"
        case .goodNight: "Bonne nuit"
        case .guest: "Invité"
        }
    }
}

enum MusicAction: String, Codable, Sendable, CaseIterable {
    case play, pause, next, previous
}
