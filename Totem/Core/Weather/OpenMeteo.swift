import Foundation

/// Requêtes et décodage Open-Meteo. Toujours `timeformat=unixtime` : avec des heures ISO locales,
/// Open-Meteo applique un décalage figé à toute la réponse, faux après un changement d'heure.
enum OpenMeteo {
    static let forecastEndpoint = "https://api.open-meteo.com/v1/forecast"
    static let airQualityEndpoint = "https://air-quality-api.open-meteo.com/v1/air-quality"
    static let timeZone = "Europe/Paris"
    static let requestTimeout: TimeInterval = 8

    static let pollenFields: [(PollenKind, String)] = [
        (.alder, "alder_pollen"), (.birch, "birch_pollen"), (.grass, "grass_pollen"),
        (.mugwort, "mugwort_pollen"), (.olive, "olive_pollen"), (.ragweed, "ragweed_pollen"),
    ]

    /// Prévisions complètes : actuel, heures (nébulosités par couche pour le ciel du soir), 8 jours
    /// (7 affichés plus la marge du soir), lever et coucher, et les quarts d'heure des deux prochaines heures.
    static func forecastURL(_ coordinates: Coordinates) -> URL {
        url(forecastEndpoint, coordinates, [
            ("current", "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,relative_humidity_2m"),
            ("hourly", "temperature_2m,precipitation_probability,weather_code,is_day,cloud_cover_low,cloud_cover_mid,cloud_cover_high,visibility"),
            ("daily", "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"),
            ("minutely_15", "precipitation"),
            ("past_minutely_15", "1"),
            ("forecast_minutely_15", "8"),
            ("forecast_days", "8"),
            ("wind_speed_unit", "kmh"),
        ])
    }

    /// Requête légère pour la pluie dans l'heure, rafraîchie plus souvent que les prévisions.
    static func nowcastURL(_ coordinates: Coordinates) -> URL {
        url(forecastEndpoint, coordinates, [
            ("minutely_15", "precipitation"),
            ("past_minutely_15", "1"),
            ("forecast_minutely_15", "8"),
        ])
    }

    static func airQualityURL(_ coordinates: Coordinates) -> URL {
        url(airQualityEndpoint, coordinates, [
            ("current", (["european_aqi"] + pollenFields.map(\.1)).joined(separator: ",")),
        ])
    }

    static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: requestTimeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private static func url(_ endpoint: String, _ coordinates: Coordinates, _ items: [(String, String)]) -> URL {
        var components = URLComponents(string: endpoint)!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: "\(coordinates.latitude)"),
            URLQueryItem(name: "longitude", value: "\(coordinates.longitude)"),
        ] + items.map { URLQueryItem(name: $0.0, value: $0.1) } + [
            URLQueryItem(name: "timezone", value: timeZone),
            URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        return components.url!
    }
}

enum WeatherParseError: LocalizedError, Equatable {
    case invalid
    case incomplete

    var errorDescription: String? {
        switch self {
        case .invalid: "Réponse météo illisible."
        case .incomplete: "Réponse météo incomplète."
        }
    }
}

// MARK: Décodage

private struct ForecastResponse: Decodable {
    struct Current: Decodable {
        var temperature: Double?
        var apparent: Double?
        var code: Double?
        var isDay: Double?
        var wind: Double?
        var humidity: Double?

        enum CodingKeys: String, CodingKey {
            case temperature = "temperature_2m", apparent = "apparent_temperature", code = "weather_code"
            case isDay = "is_day", wind = "wind_speed_10m", humidity = "relative_humidity_2m"
        }
    }

    struct Hourly: Decodable {
        var time: [Double]
        var temperature: [Double?]?
        var probability: [Double?]?
        var code: [Double?]?
        var isDay: [Double?]?
        var cloudLow: [Double?]?
        var cloudMid: [Double?]?
        var cloudHigh: [Double?]?
        var visibility: [Double?]?

        enum CodingKeys: String, CodingKey {
            case time, temperature = "temperature_2m", probability = "precipitation_probability"
            case code = "weather_code", isDay = "is_day"
            case cloudLow = "cloud_cover_low", cloudMid = "cloud_cover_mid", cloudHigh = "cloud_cover_high", visibility
        }
    }

    struct Daily: Decodable {
        var time: [Double]
        var code: [Double?]?
        var max: [Double?]?
        var min: [Double?]?
        var probability: [Double?]?
        var sunrise: [Double?]?
        var sunset: [Double?]?

        enum CodingKeys: String, CodingKey {
            case time, code = "weather_code", max = "temperature_2m_max", min = "temperature_2m_min"
            case probability = "precipitation_probability_max", sunrise, sunset
        }
    }

    struct Minutely: Decodable {
        var time: [Double]
        var precipitation: [Double?]?
    }

    var current: Current?
    var hourly: Hourly?
    var daily: Daily?
    var minutely: Minutely?

    enum CodingKeys: String, CodingKey {
        case current, hourly, daily, minutely = "minutely_15"
    }
}

private struct AirQualityResponse: Decodable {
    var current: [String: Double?]?

    enum CodingKeys: String, CodingKey { case current }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Lecture champ par champ : une valeur inattendue (texte, null) n'empêche pas de lire les autres.
        guard let nested = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: .current) else {
            current = nil
            return
        }
        var values: [String: Double?] = [:]
        for key in nested.allKeys {
            values[key.stringValue] = try? nested.decodeIfPresent(Double.self, forKey: key)
        }
        current = values
    }

    struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}

private extension Array where Element == Double? {
    func at(_ index: Int) -> Double? {
        indices.contains(index) ? self[index].flatMap { $0.isFinite ? $0 : nil } : nil
    }
}

private func roundedInt(_ value: Double?) -> Int? {
    value.map { Int(jsRound($0)) }
}

enum OpenMeteoParser {
    /// Décode la réponse de prévisions. Heures sans température ou sans code écartées, probabilité absente
    /// conservée ; jours incomplets écartés ; quart d'heure ramené à son début (Open-Meteo date chaque
    /// cumul de `minutely_15` à la fin du quart d'heure qu'il couvre).
    static func forecast(_ data: Data, coordinates: Coordinates, fetchedAt: Date, time: TimeContext) throws -> ForecastData {
        let response: ForecastResponse
        do {
            response = try JSONDecoder().decode(ForecastResponse.self, from: data)
        } catch {
            throw WeatherParseError.invalid
        }
        guard let current = response.current,
              let temperature = current.temperature, let code = current.code else {
            throw WeatherParseError.incomplete
        }
        let now = CurrentWeather(
            temperatureC: temperature,
            apparentC: current.apparent ?? temperature,
            weatherCode: Int(jsRound(code)),
            isDay: (current.isDay ?? 1) == 1,
            windKmh: current.wind ?? 0,
            humidity: current.humidity ?? 0
        )
        return ForecastData(
            current: now,
            hours: hours(response.hourly),
            days: days(response.daily, time: time),
            rain: rainSlots(response.minutely),
            coordinates: coordinates,
            fetchedAt: fetchedAt
        )
    }

    /// Quarts d'heure seuls, pour la requête légère de pluie dans l'heure.
    static func rain(_ data: Data) throws -> [RainSlot] {
        do {
            return rainSlots(try JSONDecoder().decode(ForecastResponse.self, from: data).minutely)
        } catch {
            throw WeatherParseError.invalid
        }
    }

    static func airQuality(_ data: Data, fetchedAt: Date) throws -> AirQuality {
        let response: AirQualityResponse
        do {
            response = try JSONDecoder().decode(AirQualityResponse.self, from: data)
        } catch {
            throw WeatherParseError.invalid
        }
        guard let current = response.current else { throw WeatherParseError.incomplete }
        let aqi = (current["european_aqi"] ?? nil).flatMap { $0.isFinite && $0 >= 0 ? Int(jsRound($0)) : nil }
        let pollens = OpenMeteo.pollenFields.compactMap { kind, field -> PollenLevel? in
            guard let value = current[field] ?? nil, value.isFinite else { return nil }
            return PollenLevel(kind: kind, value: max(0, value))
        }
        return AirQuality(europeanAqi: aqi, pollens: pollens, fetchedAt: fetchedAt)
    }

    private static func hours(_ hourly: ForecastResponse.Hourly?) -> [HourForecast] {
        guard let hourly else { return [] }
        return hourly.time.indices.compactMap { index in
            guard let temperature = hourly.temperature?.at(index),
                  let code = roundedInt(hourly.code?.at(index)) else { return nil }
            return HourForecast(
                time: Date(timeIntervalSince1970: hourly.time[index]),
                temperatureC: temperature,
                precipitationProbability: roundedInt(hourly.probability?.at(index)),
                weatherCode: code,
                isDay: hourly.isDay?.at(index).map { $0 == 1 },
                clouds: clouds(hourly, index)
            )
        }
    }

    /// Les trois couches ou rien : une couche manquante fausserait le ciel du soir.
    private static func clouds(_ hourly: ForecastResponse.Hourly, _ index: Int) -> CloudLayers? {
        guard let low = hourly.cloudLow?.at(index), let mid = hourly.cloudMid?.at(index),
              let high = hourly.cloudHigh?.at(index) else { return nil }
        return CloudLayers(low: low, mid: mid, high: high, visibilityMeters: hourly.visibility?.at(index))
    }

    private static func days(_ daily: ForecastResponse.Daily?, time: TimeContext) -> [DayForecast] {
        guard let daily else { return [] }
        return daily.time.indices.compactMap { index in
            guard let min = daily.min?.at(index), let max = daily.max?.at(index),
                  let code = roundedInt(daily.code?.at(index)) else { return nil }
            // Minuit à Paris recalculé par le calendrier, jamais par `utc_offset_seconds`.
            return DayForecast(
                date: time.startOfDay(Date(timeIntervalSince1970: daily.time[index])),
                minC: min,
                maxC: max,
                weatherCode: code,
                precipitationProbabilityMax: roundedInt(daily.probability?.at(index)),
                sunrise: daily.sunrise?.at(index).map { Date(timeIntervalSince1970: $0) },
                sunset: daily.sunset?.at(index).map { Date(timeIntervalSince1970: $0) }
            )
        }
    }

    private static func rainSlots(_ minutely: ForecastResponse.Minutely?) -> [RainSlot] {
        guard let minutely else { return [] }
        return minutely.time.indices.compactMap { index in
            guard let value = minutely.precipitation?.at(index) else { return nil }
            return RainSlot(start: Date(timeIntervalSince1970: minutely.time[index] - RainSlot.duration),
                            precipitationMm: max(0, value))
        }
    }
}

/// Fenêtres affichées, recalculées à chaque lecture par rapport à maintenant, même depuis le cache.
enum WeatherWindow {
    static let hourCount = 12
    static let dayCount = 7

    /// Heures dont la fin est encore à venir : l'heure en cours est incluse.
    static func hours(_ hours: [HourForecast], now: Date, count: Int = hourCount) -> [HourForecast] {
        Array(hours.filter { $0.time.addingTimeInterval(3600) > now }.sorted { $0.time < $1.time }.prefix(count))
    }

    /// Jours à partir d'aujourd'hui à Paris.
    static func days(_ days: [DayForecast], now: Date, time: TimeContext, count: Int = dayCount) -> [DayForecast] {
        let today = time.startOfDay(now)
        return Array(days.filter { $0.date >= today }.sorted { $0.date < $1.date }.prefix(count))
    }

    static func snapshot(_ data: ForecastData, now: Date, time: TimeContext) -> WeatherSnapshot {
        WeatherSnapshot(current: data.current, hourly: hours(data.hours, now: now),
                        daily: days(data.days, now: now, time: time), fetchedAt: data.fetchedAt,
                        sunsetSky: SunsetSkyRules.outlook(hours: data.hours, days: data.days, now: now, time: time))
    }

    /// Journée dont la page montre le lever et le coucher : aujourd'hui, puis demain une fois le soleil couché.
    static func displayedSun(now: Date, today: DayForecast?, tomorrow: DayForecast?) -> DayForecast? {
        if let sunset = today?.sunset, now >= sunset, let tomorrow { return tomorrow }
        return today ?? tomorrow
    }

    /// Lever et coucher du jour de `now` à Paris, pour l'affichage et les automatisations.
    static func sun(on day: Date, in days: [DayForecast], time: TimeContext) -> (sunrise: Date?, sunset: Date?) {
        let start = time.startOfDay(day)
        let match = days.first { $0.date == start }
        return (match?.sunrise, match?.sunset)
    }
}
