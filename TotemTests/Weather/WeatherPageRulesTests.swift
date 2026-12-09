import Foundation
import Testing
@testable import Totem

struct HourStripRulesTests {
    let now = iso("2026-12-07T16:20:00+01:00")

    func hours(from start: String, count: Int) -> [HourForecast] {
        (0..<count).map { index in
            HourForecast(time: iso(start).addingTimeInterval(Double(index) * 3600), temperatureC: 8, weatherCode: 2)
        }
    }

    func day(_ date: String, sunrise: String, sunset: String) -> DayForecast {
        DayForecast(date: iso(date), minC: 4, maxC: 11, weatherCode: 2, sunrise: iso(sunrise), sunset: iso(sunset))
    }

    @Test func sunriseAndSunsetSitAfterTheirHour() {
        let days = [day("2026-12-07T00:00:00+01:00", sunrise: "2026-12-07T08:14:00+01:00", sunset: "2026-12-07T17:21:00+01:00"),
                    day("2026-12-08T00:00:00+01:00", sunrise: "2026-12-08T08:15:00+01:00", sunset: "2026-12-08T17:21:00+01:00")]
        let items = HourStripRules.items(hours: hours(from: "2026-12-07T16:00:00+01:00", count: 24), days: days, now: now)
        #expect(items.count == 26)
        #expect(items[2] == .sunset(iso("2026-12-07T17:21:00+01:00")))
        #expect(items[1].time == iso("2026-12-07T17:00:00+01:00"))
        #expect(items[3].time == iso("2026-12-07T18:00:00+01:00"))
        let sunrise = items.firstIndex(of: .sunrise(iso("2026-12-08T08:15:00+01:00")))
        #expect(sunrise.map { items[$0 - 1].time } == iso("2026-12-08T08:00:00+01:00"))
        // Le lever d'aujourd'hui est passé, le coucher de demain est après la dernière heure (15 h).
        #expect(!items.contains(.sunrise(iso("2026-12-07T08:14:00+01:00"))))
        #expect(!items.contains(.sunset(iso("2026-12-08T17:21:00+01:00"))))
    }

    @Test func aSunriseOnTheHourKeepsItsOwnIdentity() {
        let days = [day("2026-12-08T00:00:00+01:00", sunrise: "2026-12-08T08:00:00+01:00", sunset: "2026-12-08T17:00:00+01:00")]
        let items = HourStripRules.items(hours: hours(from: "2026-12-08T07:00:00+01:00", count: 3),
                                         days: days, now: iso("2026-12-08T07:10:00+01:00"))
        #expect(items.map(\.time) == [iso("2026-12-08T07:00:00+01:00"), iso("2026-12-08T08:00:00+01:00"),
                                      iso("2026-12-08T08:00:00+01:00"), iso("2026-12-08T09:00:00+01:00")])
        #expect(Set(items.map(\.id)).count == 4)
        #expect(items[2] == .sunrise(iso("2026-12-08T08:00:00+01:00")))
    }

    @Test func noHoursNoStrip() {
        #expect(HourStripRules.items(hours: [], days: [], now: now).isEmpty)
    }

    @Test func voiceOverTurnsEightColumnsAtATimeAndStaysFull() {
        #expect(HourStripRules.leadingIndex(from: 0, pages: 1, count: 26) == 8)
        #expect(HourStripRules.leadingIndex(from: 16, pages: 1, count: 26) == 18)
        #expect(HourStripRules.leadingIndex(from: 8, pages: -1, count: 26) == 0)
        #expect(HourStripRules.leadingIndex(from: 3, pages: -1, count: 26) == 0)
        #expect(HourStripRules.leadingIndex(from: 0, pages: 1, count: 5) == 0)
    }
}

struct RainGlanceTests {
    let now = iso("2026-12-07T14:10:00+01:00")
    let format = FrenchFormat.paris

    func hour(_ time: String, _ probability: Int?) -> HourForecast {
        HourForecast(time: iso(time), temperatureC: 8, precipitationProbability: probability, weatherCode: 61)
    }

    @Test func rainInTheHourComesFirst() {
        let nowcast = RainNowcast(slots: [RainSlot(start: iso("2026-12-07T14:30:00+01:00"), precipitationMm: 0.4)],
                                  fetchedAt: now)
        let glance = RainGlance.evaluate(nowcast: nowcast, hours: [hour("2026-12-07T15:00:00+01:00", 90)], now: now,
                                         threshold: 50)
        #expect(glance == .soon(.startsAt(iso("2026-12-07T14:30:00+01:00"))))
        #expect(glance.spoken(now: now, format: format, hours: 24) == "Pluie à 14 h 30")
    }

    @Test func aFreshDryNowcastCoversTheCurrentHour() {
        let nowcast = RainNowcast(slots: [RainSlot(start: iso("2026-12-07T14:00:00+01:00"), precipitationMm: 0),
                                          RainSlot(start: iso("2026-12-07T14:15:00+01:00"), precipitationMm: 0)],
                                  fetchedAt: now.addingTimeInterval(-10 * 60))
        let hours = [hour("2026-12-07T14:00:00+01:00", 80), hour("2026-12-07T15:00:00+01:00", 49),
                     hour("2026-12-07T18:00:00+01:00", 60), hour("2026-12-07T19:00:00+01:00", 90)]
        let glance = RainGlance.evaluate(nowcast: nowcast, hours: hours, now: now, threshold: 50)
        // Les quarts d'heure frais disent l'heure en cours sèche ; 49 % n'atteint pas le seuil.
        #expect(glance == .later(start: iso("2026-12-07T18:00:00+01:00"), probability: 60))
        #expect(!glance.isNow(now))
        #expect(glance.spoken(now: now, format: format, hours: 24) == "Pluie probable vers 18 h, 60\u{00A0}%")
    }

    @Test(arguments: [nil, 31.0 * 60])
    func withoutUsableNowcastTheCurrentHourCounts(age: TimeInterval?) {
        let nowcast = age.map {
            RainNowcast(slots: [RainSlot(start: iso("2026-12-07T13:30:00+01:00"), precipitationMm: 0)],
                        fetchedAt: now.addingTimeInterval(-$0))
        }
        let hours = [hour("2026-12-07T13:00:00+01:00", 95), hour("2026-12-07T14:00:00+01:00", 80),
                     hour("2026-12-07T18:00:00+01:00", 60)]
        let glance = RainGlance.evaluate(nowcast: nowcast, hours: hours, now: now, threshold: 50)
        #expect(glance == .later(start: iso("2026-12-07T14:00:00+01:00"), probability: 80))
        #expect(glance.isNow(now))
        #expect(glance.spoken(now: now, format: format, hours: 24) == "Pluie probable maintenant, 80\u{00A0}%")
    }

    @Test func theUmbrellaSettingSetsTheThreshold() {
        let hours = [hour("2026-12-07T15:00:00+01:00", 35), hour("2026-12-07T18:00:00+01:00", 60)]
        #expect(RainGlance.evaluate(nowcast: nil, hours: hours, now: now, threshold: 30)
            == .later(start: iso("2026-12-07T15:00:00+01:00"), probability: 35))
        #expect(RainGlance.evaluate(nowcast: nil, hours: hours, now: now, threshold: 70) == .dry)
    }

    @Test func otherwiseNothing() {
        let glance = RainGlance.evaluate(nowcast: nil, hours: [hour("2026-12-07T15:00:00+01:00", nil),
                                                              hour("2026-12-07T16:00:00+01:00", 30)], now: now,
                                         threshold: 50)
        #expect(glance == .dry)
        #expect(glance.spoken(now: now, format: format, hours: 24) == "Pas de pluie prévue d'ici 24 heures")
    }
}

struct TemperatureRangeRulesTests {
    func day(_ min: Double, _ max: Double) -> DayForecast {
        DayForecast(date: iso("2026-12-07T00:00:00+01:00"), minC: min, maxC: max, weatherCode: 2)
    }

    @Test func boundsCoverEveryDayAndTheCurrentTemperature() {
        #expect(TemperatureRangeRules.bounds([day(5, 11), day(2, 9), day(6, 14)]) == 2...14)
        #expect(TemperatureRangeRules.bounds([day(5, 11)], current: 13) == 5...13)
        #expect(TemperatureRangeRules.bounds([]) == nil)
        #expect(TemperatureRangeRules.bounds([day(.nan, 11)]) == 11...11)
    }

    @Test func barsSitOnTheCommonScale() {
        let span = TemperatureRangeRules.span(min: 5, max: 11, in: 2...14)
        #expect(span.start == 0.25)
        #expect(span.end == 0.75)
        #expect(TemperatureRangeRules.position(20, in: 2...14) == 1)
        #expect(TemperatureRangeRules.position(-3, in: 2...14) == 0)
        #expect(TemperatureRangeRules.position(7, in: 7...7) == 0.5)
    }

    @Test func aFlatDayKeepsAVisibleBar() {
        let middle = TemperatureRangeRules.span(min: 8, max: 8, in: 2...14)
        #expect(abs((middle.end - middle.start) - TemperatureRangeRules.minimumSpan) < 1e-9)
        let top = TemperatureRangeRules.span(min: 14, max: 14, in: 2...14)
        #expect(abs(top.end - 1) < 1e-9)
        let swapped = TemperatureRangeRules.span(min: 11, max: 5, in: 2...14)
        #expect(swapped.start == 0.25 && swapped.end == 0.75)
    }
}

struct WindRulesTests {
    @Test func eightCompassPoints() {
        let expected: [(Double, CompassPoint?)] = [
            (0, .north), (22, .north), (23, .northEast), (90, .east), (135, .southEast), (200, .south),
            (225, .southWest), (290, .west), (293, .northWest), (338, .north), (360, .north), (-90, .west),
            (720 + 45, .northEast), (.nan, nil),
        ]
        for (degrees, point) in expected {
            #expect(CompassPoint.from(degrees: degrees) == point, "\(degrees)")
        }
        #expect(CompassPoint.west.origin == "d'ouest")
    }

    @Test func gustsOnlyWhenTheyStandOut() {
        #expect(WindRules.shownGusts(speed: 12, gusts: 31) == 31)
        #expect(WindRules.shownGusts(speed: 12, gusts: 16) == nil)
        #expect(WindRules.shownGusts(speed: 12, gusts: nil) == nil)
        #expect(WindRules.gustText(speed: 12, gusts: 31.2) == "Rafales 31 km/h")
        #expect(WindRules.gustText(speed: 12, gusts: 16) == "Sans rafales")
        #expect(WindRules.gustText(speed: 12, gusts: nil) == nil)
        #expect(WindRules.origin(speed: 12, direction: 290) == .west)
        #expect(WindRules.origin(speed: 0.4, direction: 290) == nil)
        #expect(WindRules.origin(speed: 12, direction: nil) == nil)
    }

    @Test func windIsSpokenInFull() {
        #expect(WindRules.spoken(speed: 12.4, direction: 290, gusts: 31.2) == "Vent d'ouest, 12 km/h, rafales à 31 km/h")
        #expect(WindRules.spoken(speed: 20, direction: 45, gusts: 22) == "Vent du nord-est, 20 km/h")
        #expect(WindRules.spoken(speed: 0.4, direction: 180, gusts: nil) == "Vent, 0 km/h")
    }
}

struct UVRulesTests {
    let format = FrenchFormat.paris
    let time = TimeContext.paris

    func hour(_ time: String, _ uv: Double?) -> HourForecast {
        HourForecast(time: iso(time), temperatureC: 20, weatherCode: 0, uvIndex: uv)
    }

    func days(todayMax: Double? = 6.2, tomorrowMax: Double? = 4.4) -> [DayForecast] {
        [DayForecast(date: iso("2026-07-07T00:00:00+02:00"), minC: 18, maxC: 31, weatherCode: 0,
                     sunrise: iso("2026-07-07T06:30:00+02:00"), sunset: iso("2026-07-07T21:40:00+02:00"),
                     uvIndexMax: todayMax),
         DayForecast(date: iso("2026-07-08T00:00:00+02:00"), minC: 18, maxC: 30, weatherCode: 0,
                     sunrise: iso("2026-07-08T06:31:00+02:00"), sunset: iso("2026-07-08T21:40:00+02:00"),
                     uvIndexMax: tomorrowMax)]
    }

    var summerHours: [HourForecast] {
        (6..<30).map { offset in
            let start = iso("2026-07-07T00:00:00+02:00").addingTimeInterval(Double(offset) * 3600)
            let wall = offset % 24
            let uv: Double = (11...16).contains(wall) ? 5 : (wall == 10 || wall == 17 ? 2.4 : 0)
            return HourForecast(time: start, temperatureC: 25, weatherCode: 0, uvIndex: uv)
        }
    }

    @Test func whoLevels() {
        let expected: [(Double, UVLevel)] = [(0, .low), (2.4, .low), (2.5, .moderate), (5.4, .moderate), (6, .high),
                                             (7.9, .veryHigh), (10.4, .veryHigh), (11, .extreme), (-1, .low)]
        for (index, level) in expected {
            #expect(UVLevel.level(index) == level, "\(index)")
        }
        #expect(UVLevel.veryHigh.label == "Très élevé")
    }

    @Test func protectionWindowAheadThenOngoing() {
        let morning = iso("2026-07-07T09:10:00+02:00")
        let ahead = UVRules.note(hours: summerHours.filter { $0.time.addingTimeInterval(3600) > morning },
                                 days: days(), now: morning, time: time)
        #expect(ahead == .protection(start: iso("2026-07-07T11:00:00+02:00"), end: iso("2026-07-07T17:00:00+02:00")))
        #expect(ahead.map { UVRules.text($0, now: morning, format: format) } == "Protection de 11 h à 17 h")

        let noon = iso("2026-07-07T13:30:00+02:00")
        let ongoing = UVRules.note(hours: summerHours.filter { $0.time.addingTimeInterval(3600) > noon },
                                   days: days(), now: noon, time: time)
        #expect(ongoing.map { UVRules.text($0, now: noon, format: format) } == "Protection jusqu'à 17 h")
        #expect(UVRules.spoken(index: 5.2, note: ongoing, now: noon, format: format)
                == "Indice UV 5, modéré, protection jusqu'à 17 h")
    }

    @Test func theWindowUsesTheRoundedIndexShown() {
        // 2,6 s'affiche 3 : la protection commence là ; 2,4 s'affiche 2 et reste dehors.
        let hours = summerHours.map { hour in
            var hour = hour
            if hour.uvIndex == 2.4, format.time.wallClock(of: hour.time).hour == 10 { hour.uvIndex = 2.6 }
            return hour
        }
        let morning = iso("2026-07-07T09:10:00+02:00")
        let note = UVRules.note(hours: hours, days: days(), now: morning, time: time)
        #expect(note == .protection(start: iso("2026-07-07T10:00:00+02:00"), end: iso("2026-07-07T17:00:00+02:00")))
    }

    @Test func afterTheStrongHoursItIsTodaysMaximum() {
        let evening = iso("2026-07-07T18:30:00+02:00")
        let note = UVRules.note(hours: summerHours.filter { $0.time.addingTimeInterval(3600) > evening },
                                days: days(), now: evening, time: time)
        #expect(note == .maxToday(6))
    }

    @Test func afterSunsetItIsTomorrowsMaximum() {
        let night = iso("2026-07-07T22:00:00+02:00")
        let note = UVRules.note(hours: summerHours.filter { $0.time.addingTimeInterval(3600) > night },
                                days: days(), now: night, time: time)
        #expect(note == .maxTomorrow(4))
        #expect(note.map { UVRules.text($0, now: night, format: format) } == "Maximum 4 demain")
        #expect(UVRules.note(hours: [], days: days(tomorrowMax: nil), now: night, time: time) == nil)
    }

    @Test func currentIndexFallsBackOnTheHour() {
        let now = iso("2026-07-07T13:30:00+02:00")
        var current = CurrentWeather(temperatureC: 28, apparentC: 29, weatherCode: 0, isDay: true, windKmh: 8, humidity: 40)
        #expect(UVRules.current(current, hours: summerHours, now: now) == 5)
        current.uvIndex = 6.1
        #expect(UVRules.current(current, hours: summerHours, now: now) == 6.1)
        current.uvIndex = nil
        #expect(UVRules.current(current, hours: [], now: now) == nil)
    }
}
