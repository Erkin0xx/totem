import Foundation
import Testing
@testable import Totem

struct DestinationWeatherTests {
    typealias F = WeatherExtrasFixtures

    let today = iso("2026-12-08T00:00:00+01:00")

    func day(_ offset: Int = 0, rain: Double? = nil, probability: Int? = nil, wind: Double? = nil, gusts: Double? = nil)
        -> PlaceDayForecast {
        PlaceDayForecast(date: TimeContext.paris.startOfDay(today, offsetDays: offset), minC: 2, maxC: 9, weatherCode: 3,
                         precipitationMm: rain, precipitationProbability: probability, windMaxKmh: wind, gustsMaxKmh: gusts)
    }

    func waze(_ name: String, _ latitude: Double, _ longitude: Double) -> WazeDestination {
        WazeDestination(name: name, coordinates: Coordinates(latitude: latitude, longitude: longitude))
    }

    // MARK: Lieux

    @Test func wazeDestinationsComeFirstThenTheExtraCity() {
        let work = waze("Travail", 43.56, 1.47)
        let parents = waze("Parents", 45.83, 1.26)
        let places = DestinationPlaces.places(destinations: [work, parents], extra: F.bordeaux)
        #expect(places.map(\.name) == ["Travail", "Parents", "Bordeaux"])
        #expect(places[0].id == work.id.uuidString)
        #expect(places[2].id == "bordeaux")
    }

    @Test func placesWithinAKilometreAreKeptOnce() {
        let parents = waze("Parents", 45.8340, 1.2615)
        let places = DestinationPlaces.places(destinations: [parents], extra: F.limoges)
        #expect(places.map(\.name) == ["Parents"])
        #expect(DestinationPlaces.isSamePlace(F.limoges.coordinates, parents.coordinates))
        #expect(!DestinationPlaces.isSamePlace(F.limoges.coordinates, F.bordeaux.coordinates))
    }

    @Test func atMostSixPlaces() {
        let destinations = (0..<8).map { waze("Lieu \($0)", 43 + Double($0) * 0.1, 1) }
        let places = DestinationPlaces.places(destinations: destinations, extra: F.bordeaux)
        #expect(places.count == DestinationPlaces.maxCount)
        #expect(places.last?.name == "Lieu 5")
        #expect(DestinationPlaces.places(destinations: [], extra: nil).isEmpty)
    }

    @Test func extraCityTooCloseToAWazeDestinationIsExplained() {
        let parents = waze("Parents", 45.8340, 1.2615)
        let note = DestinationPlaces.exclusionNote(extra: F.limoges, destinations: [parents])
        #expect(note == "Limoges est à moins d'un kilomètre environ de la destination Waze « Parents » : "
            + "elle n'apparaît qu'une fois, sous ce nom.")
        #expect(DestinationPlaces.exclusionNote(extra: F.bordeaux, destinations: [parents]) == nil)
    }

    @Test func extraCityBeyondTheSixPlacesIsExplained() {
        let destinations = (0..<6).map { waze("Lieu \($0)", 43 + Double($0) * 0.1, 1) }
        let note = DestinationPlaces.exclusionNote(extra: F.bordeaux, destinations: destinations)
        #expect(note == "Bordeaux n'apparaît pas : les destinations Waze occupent déjà les 6 places.")
        #expect(DestinationPlaces.exclusionNote(extra: F.bordeaux, destinations: Array(destinations.prefix(5))) == nil)
    }

    @Test func rowWithoutRecentDaysSaysSoUnlessACallIsRunning() {
        let now = iso("2026-12-08T13:50:00+01:00")
        let fresh = PlaceForecast(place: F.limoges, days: [day(0), day(1)])
        let old = PlaceForecast(place: F.limoges, days: [day(-3), day(-2)])
        #expect(DestinationRowContent.state(forecast: fresh, status: .stale("hors ligne"), now: now, time: .paris)
            == .days([day(0), day(1)]))
        #expect(DestinationRowContent.state(forecast: old, status: .stale("hors ligne"), now: now, time: .paris) == .unavailable)
        #expect(DestinationRowContent.state(forecast: nil, status: .failed("hors ligne"), now: now, time: .paris) == .unavailable)
        #expect(DestinationRowContent.state(forecast: old, status: .loaded, now: now, time: .paris) == .unavailable)
        #expect(DestinationRowContent.state(forecast: nil, status: .loading, now: now, time: .paris) == .loading)
        #expect(DestinationRowContent.state(forecast: old, status: .idle, now: now, time: .paris) == .loading)
    }

    @Test func visibleDaysAreTodayAndTomorrow() {
        let days = [day(2), day(-1), day(1), day(0)]
        let visible = DestinationPlaces.visibleDays(days, now: iso("2026-12-08T13:50:00+01:00"), time: .paris)
        #expect(visible.map(\.date) == [day(0).date, day(1).date])
        let lateEvening = DestinationPlaces.visibleDays(days, now: iso("2026-12-09T00:10:00+01:00"), time: .paris)
        #expect(lateEvening.map(\.date) == [day(1).date, day(2).date])
    }

    // MARK: Open-Meteo groupé

    @Test func forecastURLAsksAllPlacesInOneCall() throws {
        let url = OpenMeteoMulti.forecastURL([F.limoges, F.bordeaux])
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(url.absoluteString.hasPrefix(OpenMeteo.forecastEndpoint + "?"))
        #expect(value("latitude") == "45.8336,44.8378")
        #expect(value("longitude") == "1.2611,-0.5792")
        #expect(value("forecast_days") == "3")
        #expect(value("timezone") == "Europe/Paris")
        #expect(value("timeformat") == "unixtime")
        #expect(value("daily")?.contains("precipitation_probability_max") == true)
        #expect(value("daily")?.contains("wind_gusts_10m_max") == true)
    }

    @Test func parsesTheRealMultiPlaceResponseInOrder() throws {
        let forecasts = try OpenMeteoMulti.parse(Data(F.multiForecast.utf8), places: [F.limoges, F.bordeaux], time: .paris)
        #expect(forecasts.map(\.place) == [F.limoges, F.bordeaux])
        #expect(forecasts.map(\.days.count) == [2, 2])
        let limoges = forecasts[0].days[0]
        #expect(limoges.date == today)
        #expect(limoges.minC == -2.4)
        #expect(limoges.maxC == 1.9)
        #expect(limoges.weatherCode == 77)
        #expect(limoges.precipitationMm == 0)
        #expect(limoges.precipitationProbability == 0)
        #expect(limoges.windMaxKmh == 6.2)
        #expect(limoges.gustsMaxKmh == 14.4)
        let bordeaux = forecasts[1].days[1]
        #expect(bordeaux.date == TimeContext.paris.startOfDay(today, offsetDays: 1))
        #expect(bordeaux.weatherCode == 61)
        #expect(bordeaux.maxC == 7.9)
        #expect(bordeaux.precipitationMm == 0.08)
        #expect(bordeaux.precipitationProbability == 13)
        #expect(bordeaux.gustsMaxKmh == 18.7)
    }

    @Test func parsesTheRealSinglePlaceObject() throws {
        let forecasts = try OpenMeteoMulti.parse(Data(F.singleForecast.utf8), places: [F.limoges], time: .paris)
        #expect(forecasts.count == 1)
        #expect(forecasts[0].days.count == 3)
        #expect(forecasts[0].days[2].precipitationMm == 2.35)
        #expect(forecasts[0].days[2].precipitationProbability == 81)
        #expect(forecasts[0].days[2].gustsMaxKmh == 40)
    }

    @Test func responseCountMustMatchThePlaces() {
        #expect(throws: WeatherParseError.incomplete) {
            try OpenMeteoMulti.parse(Data(F.multiForecast.utf8), places: [F.limoges], time: .paris)
        }
        #expect(throws: WeatherParseError.incomplete) {
            try OpenMeteoMulti.parse(Data(F.singleForecast.utf8), places: [F.limoges, F.bordeaux], time: .paris)
        }
        #expect(throws: WeatherParseError.invalid) {
            try OpenMeteoMulti.parse(Data("<html>".utf8), places: [F.limoges], time: .paris)
        }
    }

    @Test func daysWithoutTemperatureOrCodeAreSkipped() throws {
        let json = """
        {"daily":{"time":[1796684400,1796770800,1796857200],"weather_code":[3,null,61],
          "temperature_2m_max":[9,8,7],"temperature_2m_min":[2,1,null],"precipitation_sum":[-0.1],
          "precipitation_probability_max":[12.6]}}
        """
        let forecasts = try OpenMeteoMulti.parse(Data(json.utf8), places: [F.limoges], time: .paris)
        let days = forecasts[0].days
        #expect(days.count == 1)
        #expect(days[0].precipitationMm == 0)
        #expect(days[0].precipitationProbability == 13)
        #expect(days[0].windMaxKmh == nil)

        let empty = try OpenMeteoMulti.parse(Data(#"{"latitude":1}"#.utf8), places: [F.limoges], time: .paris)
        #expect(empty[0].days.isEmpty)
    }

    // MARK: Géocodage

    @Test func searchURLNeedsTwoCharacters() throws {
        #expect(OpenMeteoGeocoding.searchURL(" a ") == nil)
        let url = try #require(OpenMeteoGeocoding.searchURL("  Saint-Jean-de-Luz "))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.absoluteString.hasPrefix(OpenMeteoGeocoding.endpoint + "?"))
        #expect(items.first { $0.name == "name" }?.value == "Saint-Jean-de-Luz")
        #expect(items.first { $0.name == "language" }?.value == "fr")
        #expect(items.first { $0.name == "count" }?.value == "5")
    }

    @Test func parsesTheRealGeocodingResults() throws {
        let places = try OpenMeteoGeocoding.parse(Data(F.geocoding.utf8))
        #expect(places.map(\.name) == ["Carcassonne", "Carcassonne", "Aéroport de Carcassonne"])
        #expect(places[0].detail == "Occitanie, France")
        #expect(places[1].detail == "Kentucky, États-Unis")
        #expect(places[0].coordinates == Coordinates(latitude: 43.21649, longitude: 2.34863))
        #expect(places.allSatisfy { $0.id == DestinationPlaces.extraPlaceId })
    }

    @Test func noResultIsAnEmptyListAndBrokenEntriesAreDropped() throws {
        #expect(try OpenMeteoGeocoding.parse(Data(F.geocodingEmpty.utf8)).isEmpty)
        let json = #"{"results":[{"name":"Nulle part","latitude":120,"longitude":1},{"name":"Sans pays","latitude":1,"longitude":2,"country":""}]}"#
        let places = try OpenMeteoGeocoding.parse(Data(json.utf8))
        #expect(places.map(\.name) == ["Sans pays"])
        #expect(places[0].detail == nil)
        #expect(throws: WeatherParseError.invalid) { try OpenMeteoGeocoding.parse(Data("[]".utf8)) }
    }

    // MARK: Rafraîchissement

    @Test func destinationsAreFetchedOnlyWhenVisibleAndNotEmpty() {
        let places = [F.limoges]
        #expect(!DestinationRefreshPolicy.shouldFetch(cached: nil, places: places, lastFailure: nil, now: F.now,
                                                      isVisible: false, force: true))
        #expect(!DestinationRefreshPolicy.shouldFetch(cached: nil, places: [], lastFailure: nil, now: F.now,
                                                      isVisible: true, force: true))
        #expect(DestinationRefreshPolicy.shouldFetch(cached: nil, places: places, lastFailure: nil, now: F.now,
                                                     isVisible: true, force: false))
    }

    @Test func cacheLastsFifteenMinutesForTheSamePlaces() {
        let cached = DestinationForecasts(places: [PlaceForecast(place: F.limoges, days: [])],
                                          fetchedAt: F.now.addingTimeInterval(-(DestinationRefreshPolicy.ttl - 1)))
        #expect(!DestinationRefreshPolicy.shouldFetch(cached: cached, places: [F.limoges], lastFailure: nil, now: F.now,
                                                      isVisible: true, force: false))
        #expect(DestinationRefreshPolicy.shouldFetch(cached: cached, places: [F.limoges, F.bordeaux], lastFailure: nil,
                                                     now: F.now, isVisible: true, force: false))
        #expect(DestinationRefreshPolicy.shouldFetch(cached: cached, places: [F.limoges], lastFailure: nil,
                                                     now: F.now.addingTimeInterval(1), isVisible: true, force: false))
        #expect(DestinationRefreshPolicy.shouldFetch(cached: cached, places: [F.limoges], lastFailure: nil, now: F.now,
                                                     isVisible: true, force: true))
    }

    @Test func destinationsWaitAMinuteAfterAFailure() {
        #expect(!DestinationRefreshPolicy.shouldFetch(cached: nil, places: [F.limoges], lastFailure: F.now.addingTimeInterval(-59),
                                                      now: F.now, isVisible: true, force: true))
        #expect(DestinationRefreshPolicy.shouldFetch(cached: nil, places: [F.limoges], lastFailure: F.now.addingTimeInterval(-60),
                                                     now: F.now, isVisible: true, force: false))
    }

    // MARK: Textes

    @Test func rainText() {
        let format = FrenchFormat.paris
        #expect(DestinationText.rain(day(rain: 0, probability: 10), format: format) == "sec")
        #expect(DestinationText.rain(day(rain: 0.1, probability: 40), format: format) == "pluie 40\u{00A0}%")
        #expect(DestinationText.rain(day(rain: nil, probability: nil), format: format) == "sec")
        #expect(DestinationText.rain(day(rain: 3.4, probability: 70), format: format) == "pluie 3,4 mm")
        #expect(DestinationText.rain(day(rain: 0.2), format: format) == "pluie 0,2 mm")
        #expect(DestinationText.rain(day(rain: 12.6), format: format) == "pluie 13 mm")
    }

    @Test func windText() {
        #expect(DestinationText.wind(day(wind: nil, gusts: 80)) == nil)
        #expect(DestinationText.wind(day(wind: 22.4, gusts: 41)) == "vent 22 km/h")
        #expect(DestinationText.wind(day(wind: 37.5, gusts: 50)) == "vent 38 km/h, rafales 50")
        #expect(DestinationText.wind(day(wind: 9)) == "vent 9 km/h")
    }

    // MARK: Visibilité

    @Test func extrasRunOnlyOnTheVisibleWeatherPage() {
        #expect(WeatherExtrasVisibility.isActive(page: .weather, screen: nil, isBlackout: false, isSceneActive: true))
        #expect(!WeatherExtrasVisibility.isActive(page: .home, screen: nil, isBlackout: false, isSceneActive: true))
        #expect(!WeatherExtrasVisibility.isActive(page: nil, screen: nil, isBlackout: false, isSceneActive: true))
        #expect(!WeatherExtrasVisibility.isActive(page: .weather, screen: .standby, isBlackout: false, isSceneActive: true))
        #expect(!WeatherExtrasVisibility.isActive(page: .weather, screen: nil, isBlackout: true, isSceneActive: true))
        #expect(!WeatherExtrasVisibility.isActive(page: .weather, screen: nil, isBlackout: false, isSceneActive: false))
    }

    // MARK: Réglages

    @Test func extraPlaceIsReadTolerantly() throws {
        let old = try JSONDecoder().decode(WeatherSettings.self, from: Data(#"{"placeName":"Maison"}"#.utf8))
        #expect(old.extraPlace == nil)
        #expect(old.placeName == "Maison")
        let broken = try JSONDecoder().decode(WeatherSettings.self, from: Data(#"{"extraPlace":{"name":3}}"#.utf8))
        #expect(broken.extraPlace == nil)

        var settings = WeatherSettings()
        settings.extraPlace = F.bordeaux
        let decoded = try JSONDecoder().decode(WeatherSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.extraPlace == F.bordeaux)
    }
}
