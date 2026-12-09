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

    /// Modes que celui-ci termine sans les rejouer : Bonne nuit met fin au film sans rallumer le salon
    /// d'avant le film (sinon « Fin du film », le lendemain, rallumerait la soirée de la veille).
    var abandons: [HouseMode] {
        switch self {
        case .goodNight: [.cinema]
        case .cinema, .guest: []
        }
    }
}

enum MusicAction: String, Codable, Sendable, CaseIterable {
    case play, pause, next, previous
}
