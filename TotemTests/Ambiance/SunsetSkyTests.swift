import Foundation
import Testing
@testable import Totem

struct SunsetSkyTests {
    let paris = TimeContext.paris

    func clouds(_ low: Double, _ mid: Double, _ high: Double, visibility: Double? = 30_000) -> CloudLayers {
        CloudLayers(low: low, mid: mid, high: high, visibilityMeters: visibility)
    }

    @Test func clearSkyIsNiceAndScatteredHighCloudsAreFiery() {
        #expect(SunsetSkyRules.score(clouds(0, 0, 0)) == 70)
        #expect(SunsetSkyRules.quality(70) == .nice)
        #expect(SunsetSkyRules.score(clouds(5, 10, 40)) == 87)
        #expect(SunsetSkyRules.quality(87) == .fiery)
    }

    @Test func lowOvercastIsDull() {
        #expect(SunsetSkyRules.score(clouds(100, 50, 50)) == 9)
        #expect(SunsetSkyRules.quality(9) == .dull)
        #expect(SunsetSkyRules.score(clouds(40, 0, 30)) == 62)
    }

    @Test func thickLayersAndHazeDimTheSky() {
        #expect(SunsetSkyRules.score(clouds(0, 30, 100)) == 30)
        #expect(SunsetSkyRules.score(clouds(0, 100, 0)) == 53)
        #expect(SunsetSkyRules.score(clouds(0, 0, 0, visibility: 4_000)) == 42)
        #expect(SunsetSkyRules.score(clouds(0, 0, 0, visibility: 1_000)) == 21)
        #expect(SunsetSkyRules.score(clouds(0, 0, 0, visibility: nil)) == 70)
    }

    @Test func outOfRangeValuesAreClamped() {
        #expect(SunsetSkyRules.score(clouds(-20, 0, 0)) == 70)
        #expect(SunsetSkyRules.score(clouds(.nan, 0, 0)) == 70)
        #expect((0...100).contains(SunsetSkyRules.score(clouds(150, 150, 150))))
    }

    @Test func detailNamesTheDominantSky() {
        #expect(SunsetSkyRules.detail(clouds(0, 0, 0)) == "Ciel dégagé")
        #expect(SunsetSkyRules.detail(clouds(5, 10, 40)) == "Nuages hauts pour accrocher les couleurs")
        #expect(SunsetSkyRules.detail(clouds(90, 0, 0)) == "Nuages bas, horizon bouché")
        #expect(SunsetSkyRules.detail(clouds(0, 0, 0, visibility: 3_000)) == "Brume, horizon voilé")
    }

    // MARK: Heures et coucher

    static let fixture = """
    {"latitude":43.6,"longitude":1.44,"utc_offset_seconds":3600,"timezone":"Europe/Paris",
    "hourly_units":{"time":"unixtime","cloud_cover_low":"%","cloud_cover_mid":"%","cloud_cover_high":"%","visibility":"m"},
    "current":{"temperature_2m":8.1,"weather_code":2},
    "hourly":{"time":[1796742000,1796745600,1796749200],"temperature_2m":[8.0,7.2,6.5],"precipitation_probability":[0,0,5],
    "weather_code":[2,2,3],"is_day":[1,0,0],"cloud_cover_low":[10,20,40],"cloud_cover_mid":[20,20,20],
    "cloud_cover_high":[30,50,50],"visibility":[30000.0,24000.0,null]},
    "daily":{"time":[1796684400],"weather_code":[2],"temperature_2m_max":[11],"temperature_2m_min":[4],
    "precipitation_probability_max":[5],"sunrise":[1796714040],"sunset":[1796746860]}}
    """

    func parsed() throws -> ForecastData {
        try OpenMeteoParser.forecast(Data(Self.fixture.utf8), coordinates: .defaultHome,
                                     fetchedAt: iso("2026-12-08T14:00:00+01:00"), time: paris)
    }

    @Test func cloudLayersAreDecodedPerHour() throws {
        let hours = try parsed().hours
        #expect(paris.iso8601(hours[0].time) == "2026-12-08T16:00:00+01:00")
        #expect(hours[0].clouds == CloudLayers(low: 10, mid: 20, high: 30, visibilityMeters: 30_000))
        #expect(hours[2].clouds?.visibilityMeters == nil)
    }

    @Test func aMissingLayerLeavesTheHourWithoutClouds() throws {
        let json = """
        {"current":{"temperature_2m":8,"weather_code":2},
        "hourly":{"time":[1796742000],"temperature_2m":[8],"weather_code":[2],"cloud_cover_low":[10],"cloud_cover_mid":[null],
        "cloud_cover_high":[30]}}
        """
        let data = try OpenMeteoParser.forecast(Data(json.utf8), coordinates: .defaultHome, fetchedAt: .now, time: paris)
        #expect(data.hours.first?.clouds == nil)
    }

    @Test func sunsetCloudsAreInterpolatedAndWeightedTowardTheSunset() throws {
        let data = try parsed()
        let sunset = try #require(data.days.first?.sunset)
        #expect(paris.iso8601(sunset) == "2026-12-08T17:21:00+01:00")
        let atSunset = try #require(SunsetSkyRules.interpolated(at: sunset, in: data.hours))
        #expect(abs(atSunset.low - 27) < 0.01)
        let mixed = try #require(SunsetSkyRules.clouds(at: sunset, in: data.hours))
        #expect(abs(mixed.low - 22.5) < 0.01)
        #expect(abs(mixed.mid - 20) < 0.01)
        #expect(abs(mixed.high - (100 + 37) / 3) < 0.01)
    }

    @Test func snapshotCarriesTheSkyOfTheNextSunset() throws {
        let data = try parsed()
        let afternoon = WeatherWindow.snapshot(data, now: iso("2026-12-08T14:00:00+01:00"), time: paris)
        let sky = try #require(afternoon.sunsetSky)
        #expect(paris.iso8601(sky.sunset) == "2026-12-08T17:21:00+01:00")
        #expect(sky.quality == .fiery)
        // Encore affiché pendant la demi-heure qui suit le coucher, puis plus rien sans données du lendemain.
        #expect(WeatherWindow.snapshot(data, now: iso("2026-12-08T17:45:00+01:00"), time: paris).sunsetSky != nil)
        #expect(WeatherWindow.snapshot(data, now: iso("2026-12-08T17:52:00+01:00"), time: paris).sunsetSky == nil)
    }

    @Test func noCloudsNearTheSunsetMeansNoEstimate() {
        let far = HourForecast(time: iso("2026-12-08T09:00:00+01:00"), temperatureC: 5, weatherCode: 2,
                               clouds: clouds(0, 0, 0))
        let day = DayForecast(date: iso("2026-12-08T00:00:00+01:00"), minC: 2, maxC: 9, weatherCode: 2,
                              sunset: iso("2026-12-08T17:21:00+01:00"))
        #expect(SunsetSkyRules.outlook(hours: [far], days: [day], now: iso("2026-12-08T12:00:00+01:00"), time: paris) == nil)
    }

    @Test func forecastRequestAsksForCloudLayersInTheSameCall() {
        let url = OpenMeteo.forecastURL(.defaultHome).absoluteString
        for field in ["cloud_cover_low", "cloud_cover_mid", "cloud_cover_high", "visibility"] {
            #expect(url.contains(field))
        }
    }

    @MainActor @Test func demoWeatherHasAnEveningSky() {
        let demo = DemoWeatherService(clock: TestClock(iso("2026-12-08T14:00:00+01:00")), time: paris)
        #expect(demo.snapshot?.sunsetSky?.quality == .fiery)
    }

    // MARK: Notification

    func sky(score: Int = 87) -> SunsetSky {
        SunsetSky(sunset: iso("2026-12-08T17:21:00+01:00"), score: score, clouds: clouds(5, 10, 40))
    }

    func notify(_ clock: String, sky: SunsetSky? = nil, enabled: Bool = true, last: Date? = nil, goodNight: Bool = false) -> Bool {
        SunsetSkyRules.shouldNotify(sky: sky ?? self.sky(), now: iso("2026-12-08T\(clock):00+01:00"), enabled: enabled,
                                    lastNotifiedDay: last, isGoodNight: goodNight, time: paris)
    }

    @Test func notificationGoesOutAnHourBeforeAFierySunset() {
        #expect(!notify("16:20"))
        #expect(notify("16:21"))
        #expect(notify("16:50"))
        #expect(!notify("16:51"))
    }

    @Test func notificationIsOptionalOncePerDayAndOnlyForHighScores() {
        #expect(!notify("16:30", enabled: false))
        #expect(!notify("16:30", sky: sky(score: 70)))
        #expect(!notify("16:30", last: iso("2026-12-08T16:25:00+01:00")))
        #expect(notify("16:30", last: iso("2026-12-07T16:25:00+01:00")))
        #expect(!notify("16:30", goodNight: true))
        #expect(AmbianceSettings().sunsetNotificationEnabled == false)
    }

    @Test func notificationText() {
        let message = SunsetSkyRules.message(sky(), format: FrenchFormat(time: paris))
        #expect(message.title == "Coucher de soleil flamboyant")
        #expect(message.body == "Coucher à 17:21. Nuages hauts pour accrocher les couleurs.")
        #expect(message.tag == "ciel-du-soir")
    }
}
