import Foundation
import Testing
@testable import Totem

struct SunArcRulesTests {
    let sunrise = iso("2026-12-07T08:12:00+01:00")
    let sunset = iso("2026-12-07T17:22:00+01:00")

    @Test func progressGoesFromSunriseToSunset() {
        #expect(SunArcRules.progress(now: sunrise, sunrise: sunrise, sunset: sunset) == 0)
        #expect(SunArcRules.progress(now: sunset, sunrise: sunrise, sunset: sunset) == 1)
        let noon = sunrise.addingTimeInterval(sunset.timeIntervalSince(sunrise) / 2)
        #expect(SunArcRules.progress(now: noon, sunrise: sunrise, sunset: sunset) == 0.5)
    }

    @Test func noSunAtNightOrWithIncoherentTimes() {
        #expect(SunArcRules.progress(now: sunrise.addingTimeInterval(-60), sunrise: sunrise, sunset: sunset) == nil)
        #expect(SunArcRules.progress(now: sunset.addingTimeInterval(60), sunrise: sunrise, sunset: sunset) == nil)
        #expect(SunArcRules.progress(now: sunrise, sunrise: sunset, sunset: sunrise) == nil)
        #expect(SunArcRules.progress(now: sunrise, sunrise: nil, sunset: sunset) == nil)
    }

    @Test func pointFollowsAHalfEllipseOnTheHorizon() {
        func close(_ a: (x: Double, y: Double), _ b: (Double, Double)) -> Bool {
            abs(a.x - b.0) < 1e-9 && abs(a.y - b.1) < 1e-9
        }
        #expect(close(SunArcRules.point(progress: 0), (0, 0)))
        #expect(close(SunArcRules.point(progress: 0.5), (0.5, 1)))
        #expect(close(SunArcRules.point(progress: 1), (1, 0)))
        #expect(close(SunArcRules.point(progress: 2), (1, 0)))
        // Vitesse d'angle constante : au quart du jour, le soleil n'est pas au quart de la largeur.
        #expect(abs(SunArcRules.point(progress: 0.25).x - (1 - cos(Double.pi / 4)) / 2) < 1e-9)
    }
}

struct NextSunriseTests {
    let today = iso("2026-12-07T08:12:00+01:00")
    let tomorrow = iso("2026-12-08T08:13:00+01:00")

    @Test func beforeDawnItIsTodaysSunriseAfterDuskTomorrows() {
        #expect(SunArcRules.nextSunrise(now: iso("2026-12-07T07:30:00+01:00"), sunrises: [today, tomorrow]) == today)
        #expect(SunArcRules.nextSunrise(now: iso("2026-12-07T20:10:00+01:00"), sunrises: [tomorrow, today]) == tomorrow)
        #expect(SunArcRules.nextSunrise(now: iso("2026-12-08T20:10:00+01:00"), sunrises: [today, tomorrow]) == nil)
    }
}

struct HomeAirBadgesTests {
    let now = iso("2026-12-07T14:00:00+01:00")

    @Test func airShowsFromFair() {
        #expect(HomeAirBadges.air(AirQuality(europeanAqi: 15, pollens: [], fetchedAt: now)) == nil)
        #expect(HomeAirBadges.air(AirQuality(europeanAqi: 35, pollens: [], fetchedAt: now)) == .fair)
        #expect(HomeAirBadges.air(AirQuality(europeanAqi: 45, pollens: [], fetchedAt: now)) == .moderate)
        #expect(HomeAirBadges.air(AirQuality(europeanAqi: 85, pollens: [], fetchedAt: now)) == .veryPoor)
        #expect(HomeAirBadges.air(nil) == nil)
    }

    @Test func pollenShowsTheWorstFromModerate() {
        let low = AirQuality(europeanAqi: 10, pollens: [PollenLevel(kind: .grass, value: 2)], fetchedAt: now)
        #expect(HomeAirBadges.pollen(low) == nil)
        let mixed = AirQuality(europeanAqi: 10, pollens: [PollenLevel(kind: .grass, value: 8),
                                                          PollenLevel(kind: .birch, value: 120)], fetchedAt: now)
        #expect(HomeAirBadges.pollen(mixed)?.kind == .birch)
        #expect(HomeAirBadges.pollen(mixed)?.risk == .high)
    }
}
