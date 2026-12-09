import Foundation
import Testing
@testable import Totem

/// Géocodeur factice : compte les appels, rend un nom donné ou échoue.
@MainActor
private final class CountingNamer: PlaceNamer {
    var result: Result<String?, any Error>
    private(set) var calls = 0

    init(_ result: Result<String?, any Error>) {
        self.result = result
    }

    func name(for coordinates: Coordinates) async throws -> String? {
        calls += 1
        return try result.get()
    }
}

@MainActor
struct WeatherPlaceRulesTests {
    let paris = Coordinates(latitude: 48.8566, longitude: 2.3522)

    @Test func theNameFromTheSettingsIsShown() {
        #expect(WeatherPlaceRules.label(placeName: " Toulouse, Hippodrome ", mode: .live) == "Toulouse, Hippodrome")
        #expect(WeatherPlaceRules.label(placeName: "Bordeaux", mode: .demo) == WeatherPlaceRules.demoName)
    }

    @Test func onlyADefaultOrEmptyNameAwayFromHomeIsGeocoded() {
        let defaultName = WeatherSettings().placeName
        #expect(WeatherPlaceRules.needsGeocoding(placeName: defaultName, coordinates: paris))
        #expect(WeatherPlaceRules.needsGeocoding(placeName: "  ", coordinates: paris))
        #expect(!WeatherPlaceRules.needsGeocoding(placeName: defaultName, coordinates: .defaultHome))
        #expect(!WeatherPlaceRules.needsGeocoding(placeName: "Chez Léa", coordinates: paris))
    }

    /// État atteignable : nouvelles coordonnées enregistrées avec le champ de nom vidé (qui revient au nom par défaut).
    @Test func savingNewCoordinatesNamesThePlaceOnce() async {
        let store = SettingsStore(store: InMemoryLocalStore())
        store.value.weather.coordinates = paris
        #expect(store.value.weather.placeName == WeatherSettings().placeName)
        let namer = CountingNamer(.success("Paris, 4e Arrondissement"))
        await WeatherPlaceRules.nameIfNeeded(store, namer: namer)
        #expect(store.value.weather.placeName == "Paris, 4e Arrondissement")
        await WeatherPlaceRules.nameIfNeeded(store, namer: namer)
        #expect(namer.calls == 1)
    }

    @Test func aChosenNameIsNeverReplaced() async {
        let store = SettingsStore(store: InMemoryLocalStore())
        store.value.weather.coordinates = paris
        store.value.weather.placeName = "Chez Léa"
        let namer = CountingNamer(.success("Paris"))
        await WeatherPlaceRules.nameIfNeeded(store, namer: namer)
        #expect(store.value.weather.placeName == "Chez Léa")
        #expect(namer.calls == 0)
    }

    @Test func aFailedGeocodingKeepsTheName() async {
        let store = SettingsStore(store: InMemoryLocalStore())
        store.value.weather.coordinates = paris
        await WeatherPlaceRules.nameIfNeeded(store, namer: CountingNamer(.failure(URLError(.notConnectedToInternet))))
        #expect(store.value.weather.placeName == WeatherSettings().placeName)
    }

    @Test func geocodingPrefersTheTownThenTheDistrict() {
        #expect(WeatherPlaceRules.geocodedName(locality: "Toulouse", subLocality: "Saint-Cyprien", administrativeArea: "Occitanie") == "Toulouse, Saint-Cyprien")
        #expect(WeatherPlaceRules.geocodedName(locality: "Toulouse", subLocality: "Toulouse", administrativeArea: nil) == "Toulouse")
        #expect(WeatherPlaceRules.geocodedName(locality: nil, subLocality: nil, administrativeArea: "Occitanie") == "Occitanie")
        #expect(WeatherPlaceRules.geocodedName(locality: nil, subLocality: nil, administrativeArea: nil) == nil)
    }
}
