import Foundation

/// Puissance moyenne sur une demi-heure.
struct EnergyPoint: Identifiable, Hashable, Sendable, Codable {
    var start: Date
    var watts: Double

    var id: Date { start }
}

struct EnergyDay: Hashable, Sendable, Codable {
    /// Minuit du jour mesuré à Paris.
    var date: Date
    var points: [EnergyPoint]
    var totalKWh: Double
    var maxPowerW: Double?
    var maxPowerAt: Date?
    /// Demi-heures du jour civil : 48, 46 au passage à l'heure d'été, 50 à l'heure d'hiver.
    var expectedSlots: Int = 48
    /// Demi-heures sans mesure. Le total ne couvre alors qu'une partie de la journée.
    var missingSlots: Int = 0
    /// Faux quand seul le total journalier est connu (courbe de charge non activée).
    var hasCurve: Bool = true
}

/// Décodage tolérant : le cache écrit avant l'ajout d'un champ reste lisible.
/// Dans ce fichier, car les `CodingKeys` synthétisées n'en sortent pas.
extension EnergyDay {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(Date.self, forKey: .date)
        points = c.value(.points, default: [])
        totalKWh = c.value(.totalKWh, default: 0)
        maxPowerW = c.value(.maxPowerW, default: nil)
        maxPowerAt = c.value(.maxPowerAt, default: nil)
        expectedSlots = c.value(.expectedSlots, default: 48)
        missingSlots = c.value(.missingSlots, default: 0)
        hasCurve = c.value(.hasCurve, default: true)
    }
}

struct EnergySummary: Hashable, Sendable, Codable {
    var day: EnergyDay
    /// Même jour de la semaine précédente.
    var reference: EnergyDay?
    var pricePerKWh: Double

    var cost: Double { day.totalKWh * pricePerKWh }

    var deltaKWh: Double? {
        reference.map { day.totalKWh - $0.totalKWh }
    }
}

struct EnergySettings: Codable, Equatable, Sendable {
    var prm: String = ""
    var pricePerKWh: Double = 0.2016

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        prm = c.value(.prm, default: "")
        pricePerKWh = c.value(.pricePerKWh, default: 0.2016)
    }
}
