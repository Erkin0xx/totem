import Foundation
@testable import Totem

/// Transport enregistré : chaque requête reçoit la réponse du gestionnaire courant.
final class StubTransport: HTTPTransport, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (Int, String)
    private let lock = NSLock()
    private var handler: Handler
    private var recorded: [URLRequest] = []

    init(_ handler: @escaping Handler) {
        self.handler = handler
    }

    var requests: [URLRequest] { lock.withLock { recorded } }
    var callCount: Int { requests.count }

    func respond(_ handler: @escaping Handler) {
        lock.withLock { self.handler = handler }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let current = lock.withLock {
            recorded.append(request)
            return handler
        }
        // Laisse les appels simultanés se chevaucher, comme sur le réseau.
        await Task.yield()
        let (status, body) = try current(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}

/// Réponses Open-Meteo de la référence : 6 jours de 24 heures depuis 2026-12-06T23:00Z (minuit à Paris).
enum WeatherFixtures {
    static let now = iso("2026-12-07T13:20:00Z")
    static let firstHour = iso("2026-12-06T23:00:00Z").timeIntervalSince1970
    static let toulouse = Coordinates(latitude: 43.6045, longitude: 1.444)

    static func json(_ value: Double?) -> String {
        value.map { "\($0)" } ?? "null"
    }

    static func forecast(rain: [(offsetMinutes: Int, millimeters: Double)] = []) -> String {
        let hours = 0..<144
        let times = hours.map { "\(Int(firstHour) + $0 * 3600)" }.joined(separator: ",")
        let temperatures = hours.map { json(5 + Double($0 % 24) / 4) }.joined(separator: ",")
        let probabilities = hours.map { $0 == 15 ? "null" : "\($0 % 100)" }.joined(separator: ",")
        let codes = hours.map { $0 == 16 ? "null" : ($0 == 14 ? "61" : "3") }.joined(separator: ",")
        let isDay = hours.map { (8..<17).contains($0 % 24) ? "1" : "0" }.joined(separator: ",")
        let days = 0..<6
        let dayTimes = days.map { "\(Int(firstHour) + $0 * 86400)" }.joined(separator: ",")
        let sunrise = days.map { "\(Int(firstHour) + $0 * 86400 + 8 * 3600 + 14 * 60)" }.joined(separator: ",")
        let sunset = days.map { "\(Int(firstHour) + $0 * 86400 + 17 * 3600 + 21 * 60)" }.joined(separator: ",")
        // Quarts d'heure datés à la fin de la période couverte, comme Open-Meteo.
        let quarterBase = Int(iso("2026-12-07T13:15:00Z").timeIntervalSince1970)
        let quarters = 0..<9
        let quarterTimes = quarters.map { "\(quarterBase + $0 * 900)" }.joined(separator: ",")
        let quarterValues = quarters.map { index -> String in
            let end = quarterBase + index * 900
            let match = rain.first { quarterBase + $0.offsetMinutes * 60 == end - 900 }
            return json(match?.millimeters ?? 0)
        }.joined(separator: ",")
        return """
        {"latitude":43.6,"longitude":1.44,"utc_offset_seconds":3600,"timezone":"Europe/Paris",
        "current_units":{"time":"unixtime","temperature_2m":"°C"},
        "current":{"time":\(Int(now.timeIntervalSince1970)),"interval":900,"temperature_2m":9.3,"apparent_temperature":7.1,
        "weather_code":2,"is_day":1,"wind_speed_10m":12.6,"relative_humidity_2m":78},
        "hourly":{"time":[\(times)],"temperature_2m":[\(temperatures)],"precipitation_probability":[\(probabilities)],
        "weather_code":[\(codes)],"is_day":[\(isDay)]},
        "daily":{"time":[\(dayTimes)],"weather_code":[2,61,3,0,95,71],"temperature_2m_max":[11.2,12,10.4,9,13,4],
        "temperature_2m_min":[5.1,6,4.2,2,7,-1],"precipitation_probability_max":[10,70,30,0,null,55],
        "sunrise":[\(sunrise)],"sunset":[\(sunset)]},
        "minutely_15":{"time":[\(quarterTimes)],"precipitation":[\(quarterValues)]}}
        """
    }

    static let airQuality = """
    {"latitude":43.6,"longitude":1.45,"current_units":{"european_aqi":"EAQI"},
    "current":{"time":1796649600,"interval":3600,"european_aqi":32,"alder_pollen":22.4,"birch_pollen":0.0,
    "grass_pollen":3.1,"mugwort_pollen":null,"olive_pollen":0.0,"ragweed_pollen":null}}
    """

    /// Quarts d'heure finissant à 13:30Z, 13:45Z et 14:00Z ; le dernier, pluvieux, commence à 13:45Z.
    static var nowcast: String {
        let base = Int(iso("2026-12-07T13:30:00Z").timeIntervalSince1970)
        return """
        {"latitude":43.6,"longitude":1.44,"minutely_15":{"time":[\(base),\(base + 900),\(base + 1800)],"precipitation":[0.0,0.0,0.7]}}
        """
    }

    /// Réponse par point d'accès ; `airStatus` remplace le code HTTP de la qualité de l'air.
    static func handler(status: Int = 200, airStatus: Int? = nil) -> StubTransport.Handler {
        { request in
            let url = request.url!.absoluteString
            if url.contains("air-quality") {
                return (airStatus ?? status, airQuality)
            }
            if url.contains("hourly=") {
                return (status, forecast())
            }
            return (status, nowcast)
        }
    }
}
