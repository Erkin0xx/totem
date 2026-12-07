import Foundation

struct CurrentWeather: Hashable, Sendable, Codable {
    var temperatureC: Double
    var apparentC: Double
    var weatherCode: Int
    var isDay: Bool
    var windKmh: Double
    var humidity: Double
}

struct HourForecast: Identifiable, Hashable, Sendable, Codable {
    var time: Date
    var temperatureC: Double
    var precipitationProbability: Int?
    var weatherCode: Int

    var id: Date { time }
}

struct DayForecast: Identifiable, Hashable, Sendable, Codable {
    /// Minuit du jour à Paris.
    var date: Date
    var minC: Double
    var maxC: Double
    var weatherCode: Int
    var precipitationProbabilityMax: Int?
    var sunrise: Date?
    var sunset: Date?

    var id: Date { date }
}

struct WeatherSnapshot: Hashable, Sendable, Codable {
    var current: CurrentWeather
    var hourly: [HourForecast]
    var daily: [DayForecast]
    var fetchedAt: Date
}

enum PollenKind: String, CaseIterable, Codable, Sendable {
    case alder, birch, grass, mugwort, olive, ragweed

    var label: String {
        switch self {
        case .alder: "Aulne"
        case .birch: "Bouleau"
        case .grass: "Graminées"
        case .mugwort: "Armoise"
        case .olive: "Olivier"
        case .ragweed: "Ambroisie"
        }
    }
}

struct PollenLevel: Hashable, Sendable, Codable {
    var kind: PollenKind
    /// Grains par m³.
    var value: Double
}

struct AirQuality: Hashable, Sendable, Codable {
    var europeanAqi: Int?
    var pollens: [PollenLevel]
    var fetchedAt: Date
}

/// Précipitations par quart d'heure (`minutely_15`).
struct RainSlot: Hashable, Sendable, Codable {
    var start: Date
    var precipitationMm: Double
}

struct RainNowcast: Hashable, Sendable, Codable {
    var slots: [RainSlot]
    var fetchedAt: Date
}

struct Coordinates: Hashable, Sendable, Codable {
    var latitude: Double
    var longitude: Double

    /// Quartier Hippodrome, Toulouse.
    static let defaultHome = Coordinates(latitude: 43.5975, longitude: 1.4122)
}
