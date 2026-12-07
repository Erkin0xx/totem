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
