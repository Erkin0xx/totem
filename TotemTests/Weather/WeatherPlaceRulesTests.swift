import Testing
@testable import Totem

struct WeatherPlaceRulesTests {
    @Test func theNameFromTheSettingsWins() {
        #expect(WeatherPlaceRules.label(placeName: " Toulouse, Hippodrome ", mode: .live, geocoded: "Blagnac") == "Toulouse, Hippodrome")
    }

    @Test func withoutANameTheCoordinatesSpeak() {
        #expect(WeatherPlaceRules.label(placeName: "  ", mode: .live, geocoded: "Toulouse, Saint-Cyprien") == "Toulouse, Saint-Cyprien")
        #expect(WeatherPlaceRules.label(placeName: "", mode: .live, geocoded: nil) == nil)
    }

    @Test func demoForecastsCarryADemoName() {
        #expect(WeatherPlaceRules.label(placeName: "Bordeaux", mode: .demo, geocoded: nil) == WeatherPlaceRules.demoName)
    }

    @Test func geocodingPrefersTheTownThenTheDistrict() {
        #expect(WeatherPlaceRules.geocodedName(locality: "Toulouse", subLocality: "Saint-Cyprien", administrativeArea: "Occitanie") == "Toulouse, Saint-Cyprien")
        #expect(WeatherPlaceRules.geocodedName(locality: "Toulouse", subLocality: "Toulouse", administrativeArea: nil) == "Toulouse")
        #expect(WeatherPlaceRules.geocodedName(locality: nil, subLocality: nil, administrativeArea: "Occitanie") == "Occitanie")
        #expect(WeatherPlaceRules.geocodedName(locality: nil, subLocality: nil, administrativeArea: nil) == nil)
    }
}
