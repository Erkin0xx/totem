import Foundation

struct CurrentWeather: Hashable, Sendable, Codable {
    var temperatureC: Double
    var apparentC: Double
    var weatherCode: Int
    var isDay: Bool
    var windKmh: Double
    var humidity: Double
    /// D'où vient le vent, en degrés (0 : nord, 90 : est) ; nil dans les anciennes données.
    var windDirection: Double? = nil
    var gustsKmh: Double? = nil
    var uvIndex: Double? = nil
}

struct HourForecast: Identifiable, Hashable, Sendable, Codable {
    var time: Date
    var temperatureC: Double
    var precipitationProbability: Int?
    var weatherCode: Int
    /// `is_day` d'Open-Meteo pour l'heure ; nil dans les anciennes données.
    var isDay: Bool?
    /// Nébulosités basse, moyenne et haute, pour le ciel du soir ; nil dans les anciennes données.
    var clouds: CloudLayers? = nil
    var uvIndex: Double? = nil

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
    var uvIndexMax: Double? = nil

    var id: Date { date }
}

struct WeatherSnapshot: Hashable, Sendable, Codable {
    var current: CurrentWeather
    var hourly: [HourForecast]
    var daily: [DayForecast]
    var fetchedAt: Date
    /// Ciel du prochain coucher de soleil, calculé sur toutes les heures reçues (pas seulement les 24 affichées).
    var sunsetSky: SunsetSky? = nil
}

/// Précipitations par quart d'heure (`minutely_15`). Le quart d'heure couvre `[start, start + 15 min[`.
struct RainSlot: Hashable, Sendable, Codable {
    var start: Date
    var precipitationMm: Double

    var end: Date { start.addingTimeInterval(RainSlot.duration) }
    static let duration: TimeInterval = 15 * 60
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

/// Prévisions brutes gardées en cache : toutes les heures et tous les jours reçus.
/// Les fenêtres affichées (24 heures, 10 jours) sont recalculées à chaque lecture par rapport à maintenant.
struct ForecastData: Hashable, Sendable, Codable {
    var current: CurrentWeather
    var hours: [HourForecast]
    var days: [DayForecast]
    var rain: [RainSlot]
    var coordinates: Coordinates
    var fetchedAt: Date
}
