import Foundation
import Testing
@testable import Totem

struct OpenMeteoParserTests {
    let paris = TimeContext.paris

    func parsed() throws -> ForecastData {
        try OpenMeteoParser.forecast(Data(WeatherFixtures.forecast().utf8), coordinates: WeatherFixtures.toulouse,
                                     fetchedAt: WeatherFixtures.now, time: paris)
    }

    @Test func current() throws {
        let current = try parsed().current
        #expect(current == CurrentWeather(temperatureC: 9.3, apparentC: 7.1, weatherCode: 2, isDay: true,
                                          windKmh: 12.6, humidity: 78, windDirection: 290, gustsKmh: 31.5,
                                          uvIndex: 1.2))
        #expect(WeatherCode.label(current.weatherCode) == "Nuageux")
    }

    @Test func twentyFourHoursFromTheCurrentHour() throws {
        let hours = WeatherWindow.hours(try parsed().hours, now: WeatherFixtures.now)
        #expect(hours.count == 24)
        #expect(paris.iso8601(hours[0].time) == "2026-12-07T14:00:00+01:00")
        #expect(hours[0].temperatureC == 8.5)
        #expect(hours[0].precipitationProbability == 14)
        #expect(hours[0].weatherCode == 61)
        #expect(hours[1].precipitationProbability == nil)
        #expect(!hours.contains { paris.iso8601($0.time) == "2026-12-07T16:00:00+01:00" })
        #expect(paris.iso8601(hours[11].time) == "2026-12-08T02:00:00+01:00")
        // L'heure de 16 h, sans code, est écartée : la 24e est le lendemain à 14 h.
        #expect(paris.iso8601(hours[23].time) == "2026-12-08T14:00:00+01:00")
        #expect(hours[0].uvIndex == 0.9)
        #expect(hours[1].uvIndex == nil, "null : inconnu, pas zéro")
    }

    @Test func daysFromTodayInParis() throws {
        let days = WeatherWindow.days(try parsed().days, now: WeatherFixtures.now, time: paris, count: 5)
        #expect(days.map { paris.iso8601($0.date) } == [
            "2026-12-07T00:00:00+01:00", "2026-12-08T00:00:00+01:00", "2026-12-09T00:00:00+01:00",
            "2026-12-10T00:00:00+01:00", "2026-12-11T00:00:00+01:00",
        ])
        #expect(days[0].minC == 5.1)
        #expect(days[0].maxC == 11.2)
        #expect(days[0].weatherCode == 2)
        #expect(days[0].precipitationProbabilityMax == 10)
        #expect(WeatherCode.label(days[1].weatherCode) == "Pluie faible")
        #expect(WeatherCode.label(days[4].weatherCode) == "Orage")
        #expect(days[4].precipitationProbabilityMax == nil)
        #expect(paris.iso8601(days[0].sunrise!) == "2026-12-07T08:14:00+01:00")
        #expect(paris.iso8601(days[0].sunset!) == "2026-12-07T17:21:00+01:00")
        #expect(days[0].uvIndexMax == 1.6)
        #expect(days[4].uvIndexMax == nil)
    }

    @Test func sunOfTomorrowOnceTheSunHasSet() throws {
        let days = WeatherWindow.days(try parsed().days, now: WeatherFixtures.now, time: paris)
        let afternoon = iso("2026-12-07T16:00:00+01:00")
        #expect(WeatherWindow.displayedSun(now: afternoon, today: days[0], tomorrow: days[1])?.date == days[0].date)
        let evening = iso("2026-12-07T17:21:00+01:00")
        let shown = WeatherWindow.displayedSun(now: evening, today: days[0], tomorrow: days[1])
        #expect(shown.map { paris.iso8601($0.sunrise!) } == "2026-12-08T08:14:00+01:00")
        #expect(shown.map { paris.iso8601($0.sunset!) } == "2026-12-08T17:21:00+01:00")
        #expect(WeatherWindow.displayedSun(now: evening, today: days[0], tomorrow: nil)?.date == days[0].date)
    }

    @Test func tenDaysAtMostAndOnlyWhatIsAvailable() throws {
        let days = WeatherWindow.days(try parsed().days, now: WeatherFixtures.now, time: paris)
        #expect(days.count == 6)
    }

    @Test func theSpareDayKeepsTenRowsPastMidnight() {
        // Réponse reçue à 23 h 50 : `forecast_days` demande un jour de plus que la liste n'en montre.
        let fetchedDay = iso("2026-12-07T00:00:00+01:00")
        let fetched = (0..<(WeatherWindow.dayCount + 1)).map { offset in
            DayForecast(date: paris.startOfDay(fetchedDay, offsetDays: offset), minC: 3, maxC: 9, weatherCode: 2)
        }
        let beforeMidnight = WeatherWindow.days(fetched, now: iso("2026-12-07T23:50:00+01:00"), time: paris)
        #expect(beforeMidnight.count == WeatherWindow.dayCount)
        let afterMidnight = WeatherWindow.days(fetched, now: iso("2026-12-08T00:20:00+01:00"), time: paris)
        #expect(afterMidnight.count == WeatherWindow.dayCount)
        #expect(afterMidnight.first?.date == iso("2026-12-08T00:00:00+01:00"))
    }

    @Test func windowsMoveWithTimeEvenFromCache() throws {
        let data = try parsed()
        let later = WeatherFixtures.now.addingTimeInterval(24 * 3600)
        let snapshot = WeatherWindow.snapshot(data, now: later, time: paris)
        #expect(snapshot.daily.map { paris.calendar.component(.day, from: $0.date) } == [8, 9, 10, 11, 12])
        #expect(paris.iso8601(snapshot.hourly[0].time) == "2026-12-08T14:00:00+01:00")
        #expect(snapshot.fetchedAt == WeatherFixtures.now)
    }

    @Test func dayDatesFollowTheCalendarAcrossDaylightSaving() throws {
        // 29 mars 2026 : minuit à Paris passe de UTC+1 à UTC+2 le lendemain. Un décalage figé tomberait à 23:00.
        let first = iso("2026-03-28T23:00:00Z").timeIntervalSince1970
        let second = iso("2026-03-29T22:00:00Z").timeIntervalSince1970
        let json = """
        {"current":{"temperature_2m":10,"weather_code":0},
        "daily":{"time":[\(Int(first)),\(Int(second))],"weather_code":[0,1],"temperature_2m_max":[15,16],"temperature_2m_min":[5,6]}}
        """
        let data = try OpenMeteoParser.forecast(Data(json.utf8), coordinates: .defaultHome, fetchedAt: .now, time: paris)
        #expect(data.days.map { paris.iso8601($0.date) } == ["2026-03-29T00:00:00+01:00", "2026-03-30T00:00:00+02:00"])
    }

    @Test func incompleteResponsesAreRejected() {
        #expect(throws: WeatherParseError.incomplete) {
            try OpenMeteoParser.forecast(Data(#"{"hourly":{"time":[]}}"#.utf8), coordinates: .defaultHome,
                                         fetchedAt: .now, time: paris)
        }
        #expect(throws: WeatherParseError.invalid) {
            try OpenMeteoParser.forecast(Data("pas du json".utf8), coordinates: .defaultHome, fetchedAt: .now, time: paris)
        }
    }

    @Test func rainQuartersStartFifteenMinutesBeforeTheirTimestamp() throws {
        let slots = try OpenMeteoParser.rain(Data(WeatherFixtures.nowcast.utf8))
        #expect(slots.map(\.start) == [iso("2026-12-07T13:15:00Z"), iso("2026-12-07T13:30:00Z"), iso("2026-12-07T13:45:00Z")])
        #expect(slots[2].precipitationMm == 0.7)
    }
}

struct OpenMeteoRequestTests {
    @Test func forecastURL() {
        let url = OpenMeteo.forecastURL(WeatherFixtures.toulouse).absoluteString
        #expect(url.hasPrefix("https://api.open-meteo.com/v1/forecast?"))
        #expect(url.contains("latitude=43.6045"))
        #expect(url.contains("longitude=1.444"))
        #expect(url.contains("timezone=Europe/Paris"))
        #expect(url.contains("timeformat=unixtime"))
        #expect(url.contains("wind_speed_unit=kmh"))
        #expect(url.contains("forecast_days=11"))
        #expect(url.contains("minutely_15=precipitation"))
        let current = query(url, "current")
        #expect(current.contains("apparent_temperature"))
        #expect(current.contains("is_day"))
        for field in ["wind_speed_10m", "wind_direction_10m", "wind_gusts_10m", "uv_index"] {
            #expect(current.split(separator: ",").contains(Substring(field)))
        }
        #expect(query(url, "hourly").split(separator: ",").contains("uv_index"))
        let daily = query(url, "daily")
        #expect(daily.contains("precipitation_probability_max"))
        #expect(daily.contains("sunrise"))
        #expect(daily.contains("sunset"))
        #expect(daily.contains("uv_index_max"))
    }

    @Test func nowcastURLIsLight() {
        let url = OpenMeteo.nowcastURL(WeatherFixtures.toulouse).absoluteString
        #expect(url.contains("minutely_15=precipitation"))
        #expect(!url.contains("hourly="))
        #expect(!url.contains("daily="))
    }

    private func query(_ url: String, _ name: String) -> String {
        URLComponents(string: url)?.queryItems?.first { $0.name == name }?.value ?? ""
    }
}

struct WeatherLabelTests {
    @Test func wmoLabels() {
        let expected: [Int: String] = [
            0: "Dégagé", 2: "Nuageux", 3: "Couvert", 45: "Brouillard", 61: "Pluie faible", 75: "Neige forte",
            82: "Averses violentes", 95: "Orage", 42: "Indéterminé",
        ]
        for (code, label) in expected {
            #expect(WeatherCode.label(code) == label)
        }
    }

    @Test func nightVariantsOnlyWhenTheSkyShows() {
        #expect(WeatherCode.symbol(0, isDay: true) == "sun.max.fill")
        #expect(WeatherCode.symbol(0, isDay: false) == "moon.stars.fill")
        #expect(WeatherCode.symbol(2, isDay: false) == "cloud.moon.fill")
        #expect(WeatherCode.symbol(80, isDay: false) == "cloud.moon.rain.fill")
        #expect(WeatherCode.symbol(3, isDay: true) == WeatherCode.symbol(3, isDay: false))
        #expect(WeatherCode.symbol(42, isDay: true) == "questionmark")
    }
}

struct RainOutlookTests {
    let now = iso("2026-12-07T14:10:00+01:00")

    func nowcast(_ values: [Double], from start: String = "2026-12-07T14:00:00+01:00", fetchedAt: Date? = nil) -> RainNowcast {
        let first = iso(start)
        let slots = values.enumerated().map { index, value in
            RainSlot(start: first.addingTimeInterval(Double(index) * 900), precipitationMm: value)
        }
        return RainNowcast(slots: slots, fetchedAt: fetchedAt ?? now)
    }

    @Test func rainStartsAtTheFirstWetQuarter() {
        let outlook = RainOutlook.evaluate(nowcast([0, 0, 0.3, 1.2]), now: now)
        #expect(outlook == .startsAt(iso("2026-12-07T14:30:00+01:00")))
        #expect(outlook?.start(now: now) == iso("2026-12-07T14:30:00+01:00"))
        #expect(outlook?.text(format: FrenchFormat(time: .paris)) == "Pluie à 14 h 30")
    }

    @Test func theStartIsTheQuarterNotARoundedDelay() {
        #expect(RainOutlook.evaluate(nowcast([0, 0.2]), now: iso("2026-12-07T14:13:00+01:00"))
                == .startsAt(iso("2026-12-07T14:15:00+01:00")))
        #expect(RainOutlook.evaluate(nowcast([0, 0, 0.2]), now: iso("2026-12-07T14:07:00+01:00"))
                == .startsAt(iso("2026-12-07T14:30:00+01:00")))
    }

    @Test func theStartIsRoundedDownToFiveMinutes() {
        let slots = [RainSlot(start: iso("2026-12-07T14:07:40+01:00"), precipitationMm: 0.5)]
        let outlook = RainOutlook.evaluate(RainNowcast(slots: slots, fetchedAt: now), now: iso("2026-12-07T13:50:00+01:00"))
        #expect(outlook == .startsAt(iso("2026-12-07T14:05:00+01:00")))
        #expect(outlook?.text(format: FrenchFormat(time: .paris)) == "Pluie à 14 h 05")
        #expect(RainOutlook.roundedDown(iso("2026-12-07T09:04:59+01:00")) == iso("2026-12-07T09:00:00+01:00"))
        #expect(RainOutlook.roundedDown(iso("2026-12-07T09:05:00+01:00")) == iso("2026-12-07T09:05:00+01:00"))
        #expect(RainOutlook.roundedDown(iso("2026-12-07T23:59:59+01:00")) == iso("2026-12-07T23:55:00+01:00"))
    }

    @Test func rainStartingWithinTheCurrentFiveMinutesIsOngoing() {
        let slots = [RainSlot(start: iso("2026-12-07T14:13:00+01:00"), precipitationMm: 0.5)]
        #expect(RainOutlook.evaluate(RainNowcast(slots: slots, fetchedAt: now), now: iso("2026-12-07T14:11:00+01:00"))
                == .ongoing)
    }

    @Test func aQuarterExactlyOnTheFiveMinutesIsKept() {
        let slots = [RainSlot(start: iso("2026-12-07T14:10:00+01:00"), precipitationMm: 0.5)]
        let nowcast = RainNowcast(slots: slots, fetchedAt: now)
        #expect(RainOutlook.roundedDown(iso("2026-12-07T14:10:00+01:00")) == iso("2026-12-07T14:10:00+01:00"))
        #expect(RainOutlook.evaluate(nowcast, now: iso("2026-12-07T14:05:00+01:00"))
                == .startsAt(iso("2026-12-07T14:10:00+01:00")))
        #expect(RainOutlook.evaluate(nowcast, now: iso("2026-12-07T14:09:59+01:00"))
                == .startsAt(iso("2026-12-07T14:10:00+01:00")))
        #expect(RainOutlook.evaluate(nowcast, now: iso("2026-12-07T14:10:00+01:00")) == .ongoing)
    }

    @Test func roundingAcrossDaylightSavingChanges() {
        let format = FrenchFormat(time: .paris)
        // Passage à l'heure d'été : 2:00 n'existe pas, 3:07 devient 3:05 en heure d'été.
        let spring = RainOutlook.roundedDown(iso("2026-03-29T03:07:30+02:00"))
        #expect(spring == iso("2026-03-29T03:05:00+02:00"))
        #expect(format.clock(spring) == "3:05")
        // Retour à l'heure d'hiver : 2:07 existe deux fois, chacune reste dans son heure.
        let firstPass = RainOutlook.roundedDown(iso("2026-10-25T02:07:00+02:00"))
        let secondPass = RainOutlook.roundedDown(iso("2026-10-25T02:07:00+01:00"))
        #expect(firstPass == iso("2026-10-25T02:05:00+02:00"))
        #expect(secondPass == iso("2026-10-25T02:05:00+01:00"))
        #expect(format.spokenClock(firstPass) == "2 h 05")
        #expect(format.spokenClock(secondPass) == "2 h 05")
        let slots = [RainSlot(start: iso("2026-03-29T03:07:00+02:00"), precipitationMm: 0.5)]
        #expect(RainOutlook.evaluate(RainNowcast(slots: slots, fetchedAt: iso("2026-03-29T01:50:00+01:00")),
                                     now: iso("2026-03-29T01:55:00+01:00"))
                == .startsAt(iso("2026-03-29T03:05:00+02:00")))
    }

    @Test func rainOngoing() {
        let outlook = RainOutlook.evaluate(nowcast([0.4, 0]), now: now)
        #expect(outlook == .ongoing)
        #expect(outlook?.start(now: now) == now)
        #expect(outlook?.text(format: FrenchFormat(time: .paris)) == "Pluie en cours")
    }

    @Test func nothingBelowTheThresholdOrBeyondTheHour() {
        #expect(RainOutlook.evaluate(nowcast([0, 0.05, 0.09, 0]), now: now) == nil)
        // Premier quart d'heure pluvieux à 15:15, soit 65 minutes plus tard.
        #expect(RainOutlook.evaluate(nowcast([0, 0, 0, 0, 0, 0.5]), now: now) == nil)
        #expect(RainOutlook.evaluate(nil, now: now) == nil)
    }

    @Test func staleDataSaysNothing() {
        let old = nowcast([0, 0, 0.3], fetchedAt: now.addingTimeInterval(-31 * 60))
        #expect(RainOutlook.evaluate(old, now: now) == nil)
    }
}

struct WeatherFreshnessTests {
    @Test func retryTextAnnouncesTheWait() {
        let now = WeatherFixtures.now
        #expect(WeatherFreshness.retryText(retryAt: now.addingTimeInterval(41.2), now: now) == "Nouvel essai dans 42 s")
        #expect(WeatherFreshness.retryText(retryAt: now, now: now) == "Nouvel essai en cours")
        #expect(WeatherFreshness.retryText(retryAt: nil, now: now) == "Nouvel essai en cours")
    }

    let format = FrenchFormat.paris
    let fetchedAt = iso("2026-12-07T14:05:00+01:00")

    @Test func upToDate() {
        let text = WeatherFreshness.text(status: .loaded, fetchedAt: fetchedAt, now: fetchedAt.addingTimeInterval(600), format: format)
        #expect(text == "Mis à jour à 14:05")
    }

    @Test func spokenFreshnessSaysTheHour() {
        #expect(WeatherFreshness.spokenText(status: .stale("Connexion impossible."), fetchedAt: fetchedAt,
                                            now: fetchedAt.addingTimeInterval(600), format: format)
                == "Hors ligne, données de 14 h 05")
        #expect(WeatherFreshness.spokenText(status: .loaded, fetchedAt: fetchedAt, now: iso("2026-12-08T08:00:00+01:00"),
                                            format: format) == "Hors ligne, données d'hier 14 h 05")
    }

    @Test func offlineAfterAFailureOrWhenTooOld() {
        #expect(WeatherFreshness.text(status: .stale("Connexion impossible."), fetchedAt: fetchedAt,
                                      now: fetchedAt.addingTimeInterval(600), format: format) == "Hors ligne, données de 14:05")
        #expect(WeatherFreshness.isOffline(status: .loaded, fetchedAt: fetchedAt, now: fetchedAt.addingTimeInterval(36 * 60)))
        #expect(WeatherFreshness.text(status: .loaded, fetchedAt: fetchedAt, now: iso("2026-12-08T08:00:00+01:00"),
                                      format: format) == "Hors ligne, données d'hier 14:05")
        #expect(WeatherFreshness.text(status: .loaded, fetchedAt: fetchedAt, now: iso("2026-12-10T08:00:00+01:00"),
                                      format: format) == "Hors ligne, données du 7 décembre 14:05")
    }

    @Test func daylightFromSunriseAndSunset() {
        let day = DayForecast(date: iso("2026-12-07T00:00:00+01:00"), minC: 2, maxC: 9, weatherCode: 0,
                              sunrise: iso("2026-12-07T08:14:00+01:00"), sunset: iso("2026-12-07T17:21:00+01:00"))
        #expect(WeatherFreshness.isDaylight(at: iso("2026-12-07T12:00:00+01:00"), days: [day], time: .paris))
        #expect(!WeatherFreshness.isDaylight(at: iso("2026-12-07T17:30:00+01:00"), days: [day], time: .paris))
        #expect(!WeatherFreshness.isDaylight(at: iso("2026-12-07T08:00:00+01:00"), days: [day], time: .paris))
    }
}

struct WeatherGlanceTests {
    let format = FrenchFormat.paris

    @Test func rainChanceOnlyWhenItMatters() {
        #expect(RainChance.shown(nil) == nil)
        #expect(RainChance.shown(29) == nil)
        #expect(RainChance.shown(30) == 30)
        #expect(RainChance.shown(80) == 80)
        #expect(RainChance.shown(120) == 100)
    }

    @Test func currentWeatherIsSpokenInFull() {
        let day = DayForecast(date: iso("2026-12-07T00:00:00+01:00"), minC: 4.6, maxC: 11.2, weatherCode: 61)
        #expect(WeatherSpeech.current(temperatureC: 9.3, code: 2, day: day, format: format)
                == "Maintenant 9°, nuageux, maximum 11°, minimum 5°")
        #expect(WeatherSpeech.current(temperatureC: 9.3, code: 2, apparentC: 6.6, day: day, format: format)
                == "Maintenant 9°, nuageux, ressenti 7°, maximum 11°, minimum 5°")
        #expect(WeatherSpeech.current(temperatureC: -0.2, code: 0, day: nil, format: format).hasPrefix("Maintenant 0°, "))
    }

    @Test func forecastsAreSpokenWithTheChanceOnlyWhenItMatters() {
        let dry = HourForecast(time: iso("2026-12-07T14:00:00+01:00"), temperatureC: 8.5, precipitationProbability: 10,
                               weatherCode: 2)
        let wet = HourForecast(time: iso("2026-12-07T15:00:00+01:00"), temperatureC: 8, precipitationProbability: 60,
                               weatherCode: 61)
        let now = iso("2026-12-07T10:00:00+01:00")
        #expect(WeatherSpeech.hour(dry, now: now, format: format) == "14 h, 9°, nuageux")
        #expect(WeatherSpeech.hour(wet, now: now, format: format)
            == "15 h, 8°, \(WeatherCode.label(61).lowercased()), pluie 60\u{00A0}%")
        let night = HourForecast(time: iso("2026-12-08T02:00:00+01:00"), temperatureC: 7, weatherCode: 3)
        #expect(WeatherSpeech.hour(night, now: now, format: format) == "Demain 2 h, 7°, couvert")
        #expect(WeatherSpeech.currentHour(temperatureC: 8.6, code: 2, probability: 40, format: format)
            == "Maintenant, 9°, nuageux, pluie 40\u{00A0}%")
        #expect(WeatherSpeech.currentHour(temperatureC: 8.6, code: 2, probability: 10, format: format)
            == "Maintenant, 9°, nuageux")
        let tomorrow = DayForecast(date: iso("2026-12-08T00:00:00+01:00"), minC: 6, maxC: 12, weatherCode: 2,
                                   precipitationProbabilityMax: 70)
        #expect(WeatherSpeech.day(tomorrow, now: now, format: format) == "Demain, nuageux, de 6° à 12°, pluie 70\u{00A0}%")
    }

    @Test func sunAndRainSlotsAreSpokenWithSpokenClocks() {
        let sunrise = iso("2026-12-07T08:14:00+01:00")
        let sunset = iso("2026-12-07T17:21:00+01:00")
        #expect(WeatherSpeech.sun(sunrise: sunrise, sunset: sunset, sunsetQuality: nil, format: format)
                == "Lever à 8 h 14, coucher à 17 h 21")
        #expect(WeatherSpeech.sun(sunrise: sunrise, sunset: sunset, sunsetQuality: .nice, format: format)
                == "Lever à 8 h 14, coucher à 17 h 21, beau coucher de soleil")
        #expect(WeatherSpeech.sun(sunrise: sunrise, sunset: sunset, sunsetQuality: nil, isTomorrow: true, format: format)
                == "Demain, lever à 8 h 14, coucher à 17 h 21")
        let slot = RainSlot(start: iso("2026-12-07T20:45:00+01:00"), precipitationMm: 0.4)
        #expect(WeatherSpeech.rainSlot(slot, format: format) == "20 h 45 : 0,4 mm")
    }

    @Test func sparkleOnlyForANiceSunsetShownOnTheArc() {
        let sunset = iso("2026-12-07T17:21:00+01:00")
        let clear = CloudLayers(low: 0, mid: 0, high: 0)
        let fiery = SunsetSky(sunset: sunset, score: 90, clouds: clear)
        let dull = SunsetSky(sunset: sunset, score: 5, clouds: clear)
        #expect(fiery.quality >= .nice)
        #expect(SunsetSparkle.isShown(sky: fiery, displayedSunset: sunset))
        #expect(!SunsetSparkle.isShown(sky: fiery, displayedSunset: sunset.addingTimeInterval(86_400 + 60)))
        #expect(!SunsetSparkle.isShown(sky: dull, displayedSunset: sunset))
        #expect(!SunsetSparkle.isShown(sky: nil, displayedSunset: sunset))
        #expect(!SunsetSparkle.isShown(sky: fiery, displayedSunset: nil))
    }
}
