import Foundation

enum PresenceKind: String, Codable, Sendable {
    case arrive, leave
}

enum PresenceSource: String, Codable, Sendable {
    case wifi, location, carplay
}

struct PresenceEvent: Identifiable, Hashable, Sendable {
    var id: UUID
    var kind: PresenceKind
    var source: PresenceSource
    var createdAt: Date
}

enum PresenceState: String, Codable, Sendable {
    case unknown, present, absent

    var label: String {
        switch self {
        case .unknown: "Inconnu"
        case .present: "Présent"
        case .absent: "Absent"
        }
    }
}

/// Changement d'état effectif (une arrivée en étant déjà présent n'en produit pas).
struct PresenceTransition: Hashable, Sendable {
    var from: PresenceState
    var to: PresenceState
    var event: PresenceEvent
}
