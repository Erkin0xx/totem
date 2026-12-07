import Foundation

struct WeatherSettings: Codable, Equatable, Sendable {
    var coordinates: Coordinates = .defaultHome
    var placeName: String = "Toulouse, Hippodrome"

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        coordinates = c.value(.coordinates, default: .defaultHome)
        placeName = c.value(.placeName, default: "Toulouse, Hippodrome")
    }
}
