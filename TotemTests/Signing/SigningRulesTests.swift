import Foundation
import Testing
@testable import Totem

struct SigningRulesTests {
    let format = FrenchFormat.paris
    let expiration = ProfileFixture.expiration

    @Test func bannerShowsFromTwoDaysBefore() {
        #expect(!SigningRules.shouldWarn(expiration: expiration, now: expiration.addingTimeInterval(-2 * 86_400 - 1)))
        #expect(SigningRules.shouldWarn(expiration: expiration, now: expiration.addingTimeInterval(-2 * 86_400)))
        #expect(SigningRules.shouldWarn(expiration: expiration, now: expiration.addingTimeInterval(3_600)))
        #expect(!SigningRules.shouldWarn(expiration: nil, now: expiration))
    }

    @Test func bannerMessage() {
        #expect(SigningRules.bannerMessage(expiration: expiration, now: iso("2026-12-06T10:00:00+01:00"), format: format) == nil)
        #expect(SigningRules.bannerMessage(expiration: expiration, now: iso("2026-12-08T10:00:00+01:00"), format: format)
            == "Le profil de Totem expire demain à 14:32. Rafraîchir dans SideStore.")
        #expect(SigningRules.bannerMessage(expiration: expiration, now: iso("2026-12-09T08:00:00+01:00"), format: format)
            == "Le profil de Totem expire aujourd'hui à 14:32. Rafraîchir dans SideStore.")
        #expect(SigningRules.bannerMessage(expiration: expiration, now: iso("2026-12-07T23:00:00+01:00"), format: format)
            == "Le profil de Totem expire mercredi 9 à 14:32. Rafraîchir dans SideStore.")
        #expect(SigningRules.bannerMessage(expiration: expiration, now: iso("2026-12-09T15:00:00+01:00"), format: format)
            == "Le profil de Totem a expiré. Rafraîchir dans SideStore.")
    }

    @Test func bannerRefreshDatesBeforeTheWarning() {
        let dates = SigningRules.bannerRefreshDates(expiration: expiration, now: iso("2026-12-06T10:00:00+01:00"), time: .paris)
        #expect(dates == [
            iso("2026-12-07T14:32:00+01:00"),
            iso("2026-12-08T00:00:00+01:00"),
            iso("2026-12-09T00:00:00+01:00"),
            expiration,
        ])
    }

    @Test func bannerRefreshDatesDuringTheWarning() {
        let dates = SigningRules.bannerRefreshDates(expiration: expiration, now: iso("2026-12-08T10:00:00+01:00"), time: .paris)
        #expect(dates == [iso("2026-12-09T00:00:00+01:00"), expiration])
        let lastDay = SigningRules.bannerRefreshDates(expiration: expiration, now: iso("2026-12-09T08:00:00+01:00"), time: .paris)
        #expect(lastDay == [expiration])
    }

    @Test func bannerRefreshDatesAtMidnightExpiration() {
        let midnight = iso("2026-12-09T00:00:00+01:00")
        let dates = SigningRules.bannerRefreshDates(expiration: midnight, now: iso("2026-12-06T10:00:00+01:00"), time: .paris)
        #expect(dates == [iso("2026-12-07T00:00:00+01:00"), iso("2026-12-08T00:00:00+01:00"), midnight])
    }

    @Test func bannerRefreshDatesFollowParisMidnightsAcrossDST() {
        let dates = SigningRules.bannerRefreshDates(expiration: iso("2027-03-29T12:00:00+02:00"),
                                                    now: iso("2027-03-27T13:00:00+01:00"), time: .paris)
        #expect(dates == [
            iso("2027-03-28T00:00:00+01:00"),
            iso("2027-03-29T00:00:00+02:00"),
            iso("2027-03-29T12:00:00+02:00"),
        ])
    }

    @Test func noRefreshDatesWithoutExpirationOrOnceExpired() {
        #expect(SigningRules.bannerRefreshDates(expiration: nil, now: expiration, time: .paris).isEmpty)
        #expect(SigningRules.bannerRefreshDates(expiration: expiration, now: expiration, time: .paris).isEmpty)
        #expect(SigningRules.bannerRefreshDates(expiration: expiration, now: expiration.addingTimeInterval(60), time: .paris).isEmpty)
    }

    @Test func expirationText() {
        #expect(SigningRules.expirationText(expiration, now: iso("2026-12-07T10:00:00+01:00"), format: format)
            == "Expire le mercredi 9 décembre à 14:32")
        #expect(SigningRules.expirationText(iso("2027-01-01T09:05:00+01:00"), now: iso("2026-12-28T10:00:00+01:00"), format: format)
            == "Expire le vendredi 1er janvier à 9:05")
        #expect(SigningRules.expirationText(expiration, now: iso("2026-12-10T10:00:00+01:00"), format: format)
            == "A expiré le mercredi 9 décembre à 14:32")
    }

    @Test func expirationTextFollowsParisTimeAcrossDST() {
        #expect(SigningRules.expirationText(iso("2027-03-28T01:30:00Z"), now: iso("2027-03-25T10:00:00Z"), format: format)
            == "Expire le dimanche 28 mars à 3:30")
    }

    @Test(arguments: [
        (7.0 * 86_400, "7 jours"),
        (7.0 * 86_400 - 1, "7 jours"),
        (7.0 * 86_400 - 61, "6 jours et 23 h"),
        (86_400 + 3 * 3_600 + 59, "1 jour et 3 h"),
        (86_400.0, "1 jour"),
        (5 * 3_600 + 1_800, "5 h"),
        (3_500.0, "Moins d'une heure"),
        (0.0, "Expiré"),
        (-60.0, "Expiré"),
    ] as [(TimeInterval, String)])
    func remainingText(_ seconds: TimeInterval, _ expected: String) {
        let now = iso("2026-12-07T10:00:00+01:00")
        #expect(SigningRules.remainingText(expiration: now.addingTimeInterval(seconds), now: now) == expected)
    }

    @Test func appVersionReadsInfoDictionary() {
        let version = AppVersion(infoDictionary: ["CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "42"])
        #expect(version == AppVersion(version: "0.1.0", build: "42"))
        #expect(version.text == "0.1.0 (42)")
        #expect(AppVersion(infoDictionary: nil).text == "? (?)")
    }
}
