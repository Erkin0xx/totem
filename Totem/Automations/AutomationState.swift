import Foundation

/// Mémoire minimale des automatisations, persistée pour qu'un redémarrage ne rejoue rien.
struct AutomationState: Codable, Hashable, Sendable {
    var morning = MorningLightState()
    var charge = ChargeState()
    /// Début de l'absence en cours (heure de l'événement de départ).
    var absentSince: Date?
    /// Heure à laquelle vérifier les lampes oubliées, tant que la maison est vide.
    var forgottenCheckAt: Date?
    /// Jour du dernier pense-bête envoyé : un seul par matin.
    var reminderDay: Date?
    /// Lampes allumées au dernier départ, remises à l'arrivée.
    var ambiance: LightSnapshot?
    /// Luminosité avant l'écran noir, pour la rendre si la courbe est désactivée.
    var brightnessBeforeBlackout: Double?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        morning = c.value(.morning, default: MorningLightState())
        charge = c.value(.charge, default: ChargeState())
        absentSince = c.value(.absentSince, default: nil)
        forgottenCheckAt = c.value(.forgottenCheckAt, default: nil)
        reminderDay = c.value(.reminderDay, default: nil)
        ambiance = c.value(.ambiance, default: nil)
        brightnessBeforeBlackout = c.value(.brightnessBeforeBlackout, default: nil)
    }
}

enum AutomationRule: String, Codable, Sendable, CaseIterable {
    case morningLight, brightness, blackout, battery, arrival, departure, forgottenLights, reminder

    var label: String {
        switch self {
        case .morningLight: "Lumière du matin"
        case .brightness: "Luminosité"
        case .blackout: "Écran noir"
        case .battery: "Batterie"
        case .arrival: "Arrivée"
        case .departure: "Départ"
        case .forgottenLights: "Lampes oubliées"
        case .reminder: "Pense-bête"
        }
    }

    var systemImage: String {
        switch self {
        case .morningLight: "sunrise"
        case .brightness: "sun.max"
        case .blackout: "moon"
        case .battery: "battery.75percent"
        case .arrival: "figure.walk.arrival"
        case .departure: "figure.walk.departure"
        case .forgottenLights: "lightbulb"
        case .reminder: "note.text"
        }
    }
}

/// Une ligne du journal des actions exécutées.
struct AutomationLogEntry: Codable, Hashable, Sendable, Identifiable {
    var id = UUID()
    var date: Date
    var rule: AutomationRule
    var text: String
    var isFailure = false
}

/// Journal court, le plus récent d'abord.
struct AutomationJournal: Codable, Hashable, Sendable {
    static let capacity = 40
    private(set) var entries: [AutomationLogEntry] = []

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entries = c.value(.entries, default: [])
    }

    mutating func add(_ entry: AutomationLogEntry) {
        entries.insert(entry, at: 0)
        if entries.count > Self.capacity { entries.removeLast(entries.count - Self.capacity) }
    }
}
