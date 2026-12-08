import Foundation

/// Lieu suivi en plus de la maison : destination Waze ou ville saisie dans les Réglages.
struct WeatherPlace: Identifiable, Hashable, Sendable, Codable {
    var id: String
    var name: String
    var coordinates: Coordinates
    /// Région et pays, pour distinguer deux villes du même nom dans les résultats de recherche.
    var detail: String?

    init(id: String, name: String, coordinates: Coordinates, detail: String? = nil) {
        self.id = id
        self.name = name
        self.coordinates = coordinates
        self.detail = detail
    }
}

struct PlaceDayForecast: Identifiable, Hashable, Sendable, Codable {
    /// Minuit du jour à Paris.
    var date: Date
    var minC: Double
    var maxC: Double
    var weatherCode: Int
    var precipitationMm: Double?
    var precipitationProbability: Int?
    var windMaxKmh: Double?
    var gustsMaxKmh: Double?

    var id: Date { date }
}

struct PlaceForecast: Identifiable, Hashable, Sendable, Codable {
    var place: WeatherPlace
    var days: [PlaceDayForecast]

    var id: String { place.id }
}

/// Prévisions de tous les lieux, reçues en un seul appel.
struct DestinationForecasts: Hashable, Sendable, Codable {
    var places: [PlaceForecast]
    var fetchedAt: Date

    /// Lieux et coordonnées demandés : un changement dans les Réglages rend le cache caduc.
    var key: [WeatherPlace] { places.map(\.place) }
}

enum DestinationPlaces {
    /// Au-delà, la liste ne tient plus dans la colonne et l'URL s'allonge pour rien.
    static let maxCount = 6
    static let extraPlaceId = "ville"

    /// Destinations Waze dans leur ordre, puis la ville saisie ; doublons de coordonnées écartés.
    static func places(destinations: [WazeDestination], extra: WeatherPlace?) -> [WeatherPlace] {
        var result: [WeatherPlace] = []
        let candidates = destinations.map { WeatherPlace(id: $0.id.uuidString, name: $0.name, coordinates: $0.coordinates) }
            + (extra.map { [$0] } ?? [])
        for place in candidates where !result.contains(where: { isSamePlace($0.coordinates, place.coordinates) }) {
            result.append(place)
            if result.count == maxCount { break }
        }
        return result
    }

    /// À moins d'environ un kilomètre, Open-Meteo répond la même maille : un seul lieu suffit.
    static func isSamePlace(_ a: Coordinates, _ b: Coordinates) -> Bool {
        abs(a.latitude - b.latitude) < 0.01 && abs(a.longitude - b.longitude) < 0.01
    }

    /// Pourquoi la ville choisie dans les Réglages n'apparaît pas ; nil quand elle apparaît.
    static func exclusionNote(extra: WeatherPlace, destinations: [WazeDestination]) -> String? {
        if let twin = destinations.first(where: { isSamePlace($0.coordinates, extra.coordinates) }) {
            return "\(extra.name) est à moins d'un kilomètre environ de la destination Waze « \(twin.name) » : "
                + "elle n'apparaît qu'une fois, sous ce nom."
        }
        guard !places(destinations: destinations, extra: extra).contains(where: { $0.id == extra.id }) else { return nil }
        return "\(extra.name) n'apparaît pas : les destinations Waze occupent déjà les \(maxCount) places."
    }

    /// Aujourd'hui et demain à Paris.
    static func visibleDays(_ days: [PlaceDayForecast], now: Date, time: TimeContext) -> [PlaceDayForecast] {
        let today = time.startOfDay(now)
        return Array(days.filter { $0.date >= today }.sorted { $0.date < $1.date }.prefix(2))
    }
}

/// Contenu d'une ligne de destination. Sans prévision exploitable et sans appel en cours, la ligne
/// le dit au lieu d'attendre sans fin (cache trop ancien hors ligne, lieu ajouté pendant une panne).
enum DestinationRowContent: Equatable {
    case days([PlaceDayForecast])
    case loading
    case unavailable

    static let unavailableText = "Pas de prévision récente"

    static func state(forecast: PlaceForecast?, status: FetchStatus, now: Date, time: TimeContext) -> DestinationRowContent {
        let days = forecast.map { DestinationPlaces.visibleDays($0.days, now: now, time: time) } ?? []
        if !days.isEmpty { return .days(days) }
        switch status {
        case .idle, .loading: return .loading
        default: return .unavailable
        }
    }
}

/// Requête groupée Open-Meteo : une seule URL pour tous les lieux (`latitude=a,b&longitude=c,d`).
enum OpenMeteoMulti {
    /// Aujourd'hui, demain, et le surlendemain pour passer minuit sans attendre un nouvel appel.
    static let forecastDays = 3

    static func forecastURL(_ places: [WeatherPlace]) -> URL {
        var components = URLComponents(string: OpenMeteo.forecastEndpoint)!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: places.map { "\($0.coordinates.latitude)" }.joined(separator: ",")),
            URLQueryItem(name: "longitude", value: places.map { "\($0.coordinates.longitude)" }.joined(separator: ",")),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,"
                + "precipitation_probability_max,wind_speed_10m_max,wind_gusts_10m_max"),
            URLQueryItem(name: "forecast_days", value: "\(forecastDays)"),
            URLQueryItem(name: "wind_speed_unit", value: "kmh"),
            URLQueryItem(name: "timezone", value: OpenMeteo.timeZone),
            URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        return components.url!
    }

    /// Open-Meteo répond un tableau pour plusieurs lieux et un objet seul pour un lieu, dans l'ordre demandé.
    static func parse(_ data: Data, places: [WeatherPlace], time: TimeContext) throws -> [PlaceForecast] {
        let responses: [Response]
        let decoder = JSONDecoder()
        if let list = try? decoder.decode([Response].self, from: data) {
            responses = list
        } else if let single = try? decoder.decode(Response.self, from: data) {
            responses = [single]
        } else {
            throw WeatherParseError.invalid
        }
        guard responses.count == places.count else { throw WeatherParseError.incomplete }
        return zip(places, responses).map { place, response in
            PlaceForecast(place: place, days: days(response.daily, time: time))
        }
    }

    private static func days(_ daily: Response.Daily?, time: TimeContext) -> [PlaceDayForecast] {
        guard let daily else { return [] }
        return daily.time.indices.compactMap { index in
            guard let min = daily.min?.value(at: index), let max = daily.max?.value(at: index),
                  let code = daily.code?.value(at: index) else { return nil }
            return PlaceDayForecast(
                date: time.startOfDay(Date(timeIntervalSince1970: daily.time[index])),
                minC: min,
                maxC: max,
                weatherCode: Int(jsRound(code)),
                precipitationMm: daily.precipitation?.value(at: index).map { Swift.max(0, $0) },
                precipitationProbability: daily.probability?.value(at: index).map { Int(jsRound($0)) },
                windMaxKmh: daily.wind?.value(at: index),
                gustsMaxKmh: daily.gusts?.value(at: index)
            )
        }
    }

    private struct Response: Decodable {
        struct Daily: Decodable {
            var time: [Double]
            var code: [Double?]?
            var max: [Double?]?
            var min: [Double?]?
            var precipitation: [Double?]?
            var probability: [Double?]?
            var wind: [Double?]?
            var gusts: [Double?]?

            enum CodingKeys: String, CodingKey {
                case time, code = "weather_code", max = "temperature_2m_max", min = "temperature_2m_min"
                case precipitation = "precipitation_sum", probability = "precipitation_probability_max"
                case wind = "wind_speed_10m_max", gusts = "wind_gusts_10m_max"
            }
        }

        var daily: Daily?
    }
}

private extension Array where Element == Double? {
    func value(at index: Int) -> Double? {
        indices.contains(index) ? self[index].flatMap { $0.isFinite ? $0 : nil } : nil
    }
}

/// Recherche de ville par nom (géocodage Open-Meteo, sans clé).
enum OpenMeteoGeocoding {
    static let endpoint = "https://geocoding-api.open-meteo.com/v1/search"
    static let resultCount = 5

    static func searchURL(_ name: String) -> URL? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }
        var components = URLComponents(string: endpoint)!
        components.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "count", value: "\(resultCount)"),
            URLQueryItem(name: "language", value: "fr"),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components.url
    }

    /// Une réponse sans `results` veut dire « aucune ville trouvée », pas une erreur.
    static func parse(_ data: Data) throws -> [WeatherPlace] {
        let response: Response
        do {
            response = try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw WeatherParseError.invalid
        }
        return (response.results ?? []).compactMap { result in
            guard let name = result.name, let latitude = result.latitude, let longitude = result.longitude,
                  (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
            let detail = [result.admin1, result.country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
            return WeatherPlace(id: DestinationPlaces.extraPlaceId, name: name,
                                coordinates: Coordinates(latitude: latitude, longitude: longitude),
                                detail: detail.isEmpty ? nil : detail)
        }
    }

    private struct Response: Decodable {
        struct Result: Decodable {
            var name: String?
            var latitude: Double?
            var longitude: Double?
            var country: String?
            var admin1: String?
        }

        var results: [Result]?
    }
}

/// Politique des prévisions de destination : celle de la météo principale (15 minutes, une minute
/// d'attente après un échec), mais seulement quand la page Météo est visible.
enum DestinationRefreshPolicy {
    static let ttl: TimeInterval = 15 * 60
    static let failureBackoff: TimeInterval = 60

    static func shouldFetch(cached: DestinationForecasts?, places: [WeatherPlace], lastFailure: Date?, now: Date,
                            isVisible: Bool, force: Bool) -> Bool {
        guard isVisible, !places.isEmpty else { return false }
        if let lastFailure, now.timeIntervalSince(lastFailure) < failureBackoff { return false }
        if force { return true }
        guard let cached, cached.key == places else { return true }
        return now.timeIntervalSince(cached.fetchedAt) >= ttl
    }
}

/// Résumé lisible d'une journée de destination : « 12° / 4° · pluie 2 mm · vent 35 km/h ».
enum DestinationText {
    /// En dessous, la pluie n'est pas mentionnée.
    static let rainThresholdMm = 0.2
    /// Au-dessus, les rafales sont signalées en plus du vent moyen.
    static let gustThresholdKmh = 50.0

    static func rain(_ day: PlaceDayForecast, format: FrenchFormat) -> String {
        guard let millimeters = day.precipitationMm, millimeters >= rainThresholdMm else {
            if let probability = day.precipitationProbability, probability >= 30 {
                return "pluie \(format.percent(Double(probability)))"
            }
            return "sec"
        }
        let amount = millimeters < 10 ? format.decimal(millimeters) : "\(Int(jsRound(millimeters)))"
        return "pluie \(amount) mm"
    }

    static func wind(_ day: PlaceDayForecast) -> String? {
        guard let wind = day.windMaxKmh else { return nil }
        var text = "vent \(Int(jsRound(wind))) km/h"
        if let gusts = day.gustsMaxKmh, gusts >= gustThresholdKmh {
            text += ", rafales \(Int(jsRound(gusts)))"
        }
        return text
    }
}

/// Page Météo réellement à l'écran : seule condition pour appeler le radar et les destinations.
enum WeatherExtrasVisibility {
    static func isActive(page: Page?, screen: Screen?, isBlackout: Bool, isSceneActive: Bool) -> Bool {
        page == .weather && screen == nil && !isBlackout && isSceneActive
    }
}
