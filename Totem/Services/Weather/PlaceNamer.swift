import CoreLocation
import Foundation

/// Nom d'un lieu à partir de ses coordonnées (géocodage inverse).
@MainActor
protocol PlaceNamer {
    func name(for coordinates: Coordinates) async throws -> String?
}

/// Géocodage inverse d'Apple : sans autorisation de position, il ne lit que les coordonnées données.
struct AppleGeocoderPlaceNamer: PlaceNamer {
    func name(for coordinates: Coordinates) async throws -> String? {
        let location = CLLocation(latitude: coordinates.latitude, longitude: coordinates.longitude)
        let marks = try await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "fr_FR"))
        guard let mark = marks.first else { return nil }
        return WeatherPlaceRules.geocodedName(locality: mark.locality, subLocality: mark.subLocality,
                                              administrativeArea: mark.administrativeArea)
    }
}

/// Démo : aucun appel réseau, un nom fixe.
struct DemoPlaceNamer: PlaceNamer {
    var fixedName: String? = WeatherPlaceRules.demoName

    func name(for coordinates: Coordinates) async throws -> String? {
        fixedName
    }
}

@MainActor
enum PlaceNamerFactory {
    static func make(mode: ServiceMode) -> any PlaceNamer {
        switch mode {
        case .live: AppleGeocoderPlaceNamer()
        case .demo: DemoPlaceNamer()
        }
    }
}
