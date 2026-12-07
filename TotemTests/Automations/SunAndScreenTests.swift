import Foundation
import Testing
@testable import Totem

struct SolarCalculatorTests {
    let paris = TimeContext.paris
    let toulouse = Coordinates(latitude: 43.6045, longitude: 1.444)

    /// Références : algorithme de la NOAA (tableur officiel), calculé à part.
    @Test(arguments: [
        ("2026-12-07T12:00:00+01:00", "2026-12-07T07:13:41Z", "2026-12-07T16:17:27Z"),
        ("2026-06-21T12:00:00+02:00", "2026-06-21T04:12:53Z", "2026-06-21T19:39:12Z"),
        ("2026-03-29T12:00:00+02:00", "2026-03-29T05:41:28Z", "2026-03-29T18:17:13Z"),
        ("2026-10-25T12:00:00+01:00", "2026-10-25T06:20:40Z", "2026-10-25T16:55:13Z"),
    ])
    func matchesNOAAForToulouse(day: String, sunrise: String, sunset: String) throws {
        let sun = try #require(SolarCalculator.sunTimes(on: iso(day), at: toulouse, time: paris))
        #expect(abs(sun.sunrise.timeIntervalSince(iso(sunrise))) < 60)
        #expect(abs(sun.sunset.timeIntervalSince(iso(sunset))) < 60)
        #expect(sun.source == .computed)
    }

    @Test func wallClockAroundDaylightSaving() throws {
        // Le calcul rend des instants : l'heure murale suit le changement d'heure.
        let before = try #require(SolarCalculator.sunTimes(on: iso("2026-03-28T12:00:00+01:00"), at: toulouse, time: paris))
        let after = try #require(SolarCalculator.sunTimes(on: iso("2026-03-29T12:00:00+02:00"), at: toulouse, time: paris))
        #expect(paris.wallClock(of: before.sunrise).hour == 6)
        #expect(paris.wallClock(of: after.sunrise).hour == 7)
    }

    @Test func polarDayHasNoSunset() {
        let svalbard = Coordinates(latitude: 78.2, longitude: 15.6)
        #expect(SolarCalculator.sunTimes(on: iso("2026-06-21T12:00:00+02:00"), at: svalbard, time: paris) == nil)
        let fallback = SunTimes.resolve(for: iso("2026-06-21T12:00:00+02:00"), forecast: [], coordinates: svalbard, time: paris)
        #expect(fallback.source == .fixed)
    }

    @Test func weatherWinsWhenItCoversTheDay() {
        let day = paris.startOfDay(iso("2026-12-07T12:00:00+01:00"))
        let forecast = [DayForecast(date: day, minC: 2, maxC: 9, weatherCode: 2, precipitationProbabilityMax: nil,
                                    sunrise: iso("2026-12-07T08:14:00+01:00"), sunset: iso("2026-12-07T17:21:00+01:00"))]
        let sun = SunTimes.resolve(for: iso("2026-12-07T15:00:00+01:00"), forecast: forecast, coordinates: toulouse, time: paris)
        #expect(sun == SunTimes(sunrise: iso("2026-12-07T08:14:00+01:00"), sunset: iso("2026-12-07T17:21:00+01:00"), source: .weather))
        // Prévision d'un autre jour ou sans lever : calcul local.
        let tomorrow = SunTimes.resolve(for: iso("2026-12-08T15:00:00+01:00"), forecast: forecast, coordinates: toulouse, time: paris)
        #expect(tomorrow.source == .computed)
        let empty = SunTimes.resolve(for: iso("2026-12-07T15:00:00+01:00"), forecast: [], coordinates: toulouse, time: paris)
        #expect(empty.source == .computed)
    }

    @Test func darknessIncludesTheMarginBeforeSunset() {
        let sun = SunTimes(sunrise: iso("2026-12-07T08:14:00+01:00"), sunset: iso("2026-12-07T17:21:00+01:00"), source: .weather)
        #expect(sun.isDark(at: iso("2026-12-07T07:00:00+01:00")))
        #expect(!sun.isDark(at: iso("2026-12-07T12:00:00+01:00")))
        #expect(!sun.isDark(at: iso("2026-12-07T16:50:00+01:00"), marginBeforeSunset: 30 * 60))
        #expect(sun.isDark(at: iso("2026-12-07T16:51:00+01:00"), marginBeforeSunset: 30 * 60))
        #expect(sun.isDark(at: iso("2026-12-07T17:21:00+01:00")))
    }
}

struct BrightnessCurveTests {
    let sun = SunTimes(sunrise: iso("2026-12-07T08:14:00+01:00"), sunset: iso("2026-12-07T17:21:00+01:00"), source: .weather)

    private func level(_ date: String, transition: Int = 60) -> Double {
        BrightnessCurve.level(at: iso(date), sun: sun, day: 1, night: 0.25, transitionMinutes: transition)
    }

    @Test func fullByDayLowByNight() {
        #expect(level("2026-12-07T03:00:00+01:00") == 0.25)
        #expect(level("2026-12-07T07:43:00+01:00") == 0.25)
        #expect(level("2026-12-07T08:14:00+01:00") == 0.63)
        #expect(level("2026-12-07T08:44:00+01:00") == 1)
        #expect(level("2026-12-07T12:00:00+01:00") == 1)
        #expect(level("2026-12-07T17:21:00+01:00") == 0.63)
        #expect(level("2026-12-07T17:51:00+01:00") == 0.25)
        #expect(level("2026-12-07T23:59:00+01:00") == 0.25)
    }

    @Test func transitionIsSmoothAndMonotonic() {
        var previous = 0.0
        var date = iso("2026-12-07T07:40:00+01:00")
        while date < iso("2026-12-07T08:50:00+01:00") {
            let value = BrightnessCurve.level(at: date, sun: sun, day: 1, night: 0.25, transitionMinutes: 60)
            #expect(value >= previous)
            // Pas de marche brutale : au plus 4 points d'une minute à l'autre.
            if previous > 0 { #expect(value - previous <= 0.04) }
            previous = value
            date = date.addingTimeInterval(60)
        }
        #expect(previous == 1)
    }

    @Test func zeroTransitionSwitchesAtSunriseAndSunset() {
        #expect(level("2026-12-07T08:13:00+01:00", transition: 0) == 0.25)
        #expect(level("2026-12-07T08:14:00+01:00", transition: 0) == 1)
        #expect(level("2026-12-07T17:21:00+01:00", transition: 0) == 0.25)
    }

    @Test func hugeTransitionIsClampedToHalfTheDay() {
        let noon = BrightnessCurve.level(at: iso("2026-12-07T12:47:30+01:00"), sun: sun, day: 1, night: 0.25,
                                         transitionMinutes: 24 * 60)
        #expect(noon == 1)
    }

    @Test func onlyWritesWhenTheTargetMoves() {
        #expect(BrightnessCurve.shouldApply(target: 1, lastApplied: nil))
        #expect(!BrightnessCurve.shouldApply(target: 1, lastApplied: 1))
        #expect(!BrightnessCurve.shouldApply(target: 0.634, lastApplied: 0.63))
        #expect(BrightnessCurve.shouldApply(target: 0.64, lastApplied: 0.63))
    }
}

struct BlackoutRuleTests {
    let left = iso("2026-12-07T08:30:00+01:00")

    private func black(_ now: String, presence: PresenceState = .absent, enabled: Bool = true, isBlackout: Bool = false,
                       lastInteraction: String = "2026-12-07T08:00:00+01:00") -> Bool {
        BlackoutRule.shouldTurnBlack(presence: presence, enabled: enabled, isBlackout: isBlackout, absentSince: left,
                                     lastInteraction: iso(lastInteraction), now: iso(now), relockMinutes: 5)
    }

    @Test func goesBlackRightAfterDeparture() {
        #expect(black("2026-12-07T08:30:00+01:00"))
        #expect(!black("2026-12-07T08:30:00+01:00", isBlackout: true))
        #expect(!black("2026-12-07T08:30:00+01:00", enabled: false))
        #expect(!black("2026-12-07T08:30:00+01:00", presence: .present))
        #expect(!black("2026-12-07T08:30:00+01:00", presence: .unknown))
    }

    @Test func aTouchKeepsTheScreenOnForTheRelockDelay() {
        #expect(!black("2026-12-07T09:04:00+01:00", lastInteraction: "2026-12-07T09:00:00+01:00"))
        #expect(black("2026-12-07T09:05:00+01:00", lastInteraction: "2026-12-07T09:00:00+01:00"))
    }
}
