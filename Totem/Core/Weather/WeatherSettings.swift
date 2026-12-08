import Foundation

struct WeatherSettings: Codable, Equatable, Sendable {
    var coordinates: Coordinates = .defaultHome
    var placeName: String = "Toulouse, Hippodrome"
    /// Ville suivie en plus des destinations Waze dans l'onglet Radar et destinations.
    var extraPlace: WeatherPlace?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        coordinates = c.value(.coordinates, default: .defaultHome)
        placeName = c.value(.placeName, default: "Toulouse, Hippodrome")
        extraPlace = c.value(.extraPlace, default: nil)
    }
}
