import Foundation
import Testing
@testable import Totem

struct SchoolHolidayParsingTests {
    private let time = TimeContext.paris

    private func zoneC() throws -> [SchoolHoliday] {
        try SchoolHolidayRules.parse(Data(SchoolHolidayFixtures.zoneC.utf8), time: time)
    }

    @Test func realResponseIsReadAtParisMidnight() throws {
        let holidays = try zoneC()
        // 12 lignes, dont l'été des enseignants écarté.
        #expect(holidays.count == 11)
        #expect(holidays.allSatisfy { $0.zone == "Zone C" })
        let christmas = try #require(holidays.first)
        #expect(christmas.name == "Vacances de Noël")
        #expect(christmas.start == AdminTestData.day("2026-12-19"))
        #expect(christmas.end == AdminTestData.day("2027-01-04"))
        #expect(!christmas.isStartOnly)
        let summer = try #require(holidays.first { $0.name == "Vacances d'été" })
        #expect(summer.start == AdminTestData.day("2027-07-03"))
        #expect(summer.end == AdminTestData.day("2027-09-02"))
    }

    @Test func namesFollowFrenchCapitalisation() throws {
        let names = try zoneC().map(\.name)
        #expect(names.prefix(7) == ["Vacances de Noël", "Vacances d'hiver", "Vacances de printemps", "Pont de l'Ascension",
                                    "Vacances d'été", "Vacances de la Toussaint", "Vacances de Noël"])
        #expect(SchoolHolidayRules.displayName("Début des Vacances d'Été") == "Vacances d'été")
        #expect(SchoolHolidayRules.displayName("  VACANCES DE LA TOUSSAINT ") == "Vacances de la Toussaint")
    }

    @Test func zeroLengthPeriodsBecomeOneDayOrStartOnly() throws {
        let holidays = try zoneC()
        let bridge = try #require(holidays.first { $0.name == "Pont de l'Ascension" })
        #expect(bridge.start == AdminTestData.day("2027-05-07"))
        #expect(bridge.end == AdminTestData.day("2027-05-08"))
        #expect(!bridge.isStartOnly)
        #expect(bridge.hasSyntheticEnd)
        #expect(!holidays[0].hasSyntheticEnd)
        let summer2028 = try #require(holidays.last)
        #expect(summer2028.name == "Vacances d'été")
        #expect(summer2028.start == AdminTestData.day("2028-07-04"))
        #expect(summer2028.isStartOnly)
    }

    @Test func damagedRowsAreSkippedAndAcademiesMerged() throws {
        let holidays = try SchoolHolidayRules.parse(Data(SchoolHolidayFixtures.damaged.utf8), time: time)
        #expect(holidays.map(\.name) == ["Vacances de Noël", "Vacances d'été"])
        #expect(holidays[1].start == AdminTestData.day("2027-07-03"))
        #expect(holidays[1].end == AdminTestData.day("2027-09-02"))
    }

    @Test func unreadableBodyThrows() {
        #expect(throws: (any Error).self) { try SchoolHolidayRules.parse(Data("<html>".utf8), time: time) }
        #expect(throws: (any Error).self) { try SchoolHolidayRules.parse(Data(#"{"error_code": "x"}"#.utf8), time: time) }
    }

    @Test func requestTargetsTheZoneAndUnfinishedPeriods() throws {
        let request = SchoolHolidayAPI.request(zone: "Zone C", now: iso("2026-12-08T00:30:00+01:00"), time: time)
        let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        #expect(components.host == "data.education.gouv.fr")
        #expect(components.path == "/api/explore/v2.1/catalog/datasets/fr-en-calendrier-scolaire/records")
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        // 60 jours en arrière, pour garder un été dont seul le début est publié.
        #expect(items["where"] == #"zones="Zone C" and end_date >= "2026-10-09""#)
        #expect(items["group_by"]?.contains("start_date") == true)
        #expect(items["limit"] == "100")
        #expect(request.url?.absoluteString.contains(" ") == false)
    }
}

struct SchoolHolidaySelectionTests {
    private let time = TimeContext.paris
    private var all: [SchoolHoliday] {
        (try? SchoolHolidayRules.parse(Data(SchoolHolidayFixtures.zoneC.utf8), time: time)) ?? []
    }

    @Test func nextHolidaysBeforeChristmas() {
        let status = SchoolHolidayRules.status(all, zone: "Zone C", now: iso("2026-12-08T10:00:00+01:00"), time: time)
        guard case .upcoming(let holiday, let days) = status else {
            Issue.record("Vacances à venir attendues : \(status)")
            return
        }
        #expect(holiday.name == "Vacances de Noël")
        #expect(days == 11)
        let following = SchoolHolidayRules.following(all, zone: "Zone C", now: iso("2026-12-08T10:00:00+01:00"), limit: 2, time: time)
        #expect(following.map(\.name) == ["Vacances d'hiver", "Vacances de printemps"])
    }

    @Test func holidaysInProgressCountDaysUntilReturn() {
        let status = SchoolHolidayRules.status(all, zone: "Zone C", now: iso("2026-12-25T22:00:00+01:00"), time: time)
        #expect(status == .inProgress(all[0], daysUntilReturn: 10))
        let following = SchoolHolidayRules.following(all, zone: "Zone C", now: iso("2026-12-25T22:00:00+01:00"), limit: 2, time: time)
        #expect(following.first?.name == "Vacances d'hiver")
        // Premier jour et dernier dimanche compris, jour de la reprise exclu.
        #expect(SchoolHolidayRules.status(all, zone: "Zone C", now: iso("2026-12-19T00:00:00+01:00"), time: time).holiday == all[0])
        #expect(SchoolHolidayRules.status(all, zone: "Zone C", now: iso("2027-01-03T23:59:00+01:00"), time: time)
                == .inProgress(all[0], daysUntilReturn: 1))
        let back = SchoolHolidayRules.status(all, zone: "Zone C", now: iso("2027-01-04T08:00:00+01:00"), time: time)
        #expect(back == .upcoming(all[1], daysUntilStart: 33))
    }

    @Test func startOnlySummerStaysInProgressForAWhile() {
        let summer = all.last!
        #expect(SchoolHolidayRules.status(all, zone: "Zone C", now: iso("2028-07-20T10:00:00+02:00"), time: time)
                == .inProgress(summer, daysUntilReturn: nil))
        #expect(SchoolHolidayRules.status(all, zone: "Zone C", now: iso("2028-10-01T10:00:00+02:00"), time: time) == .none)
    }

    @Test func oneDayBridgeHasNoReturnLine() {
        let bridge = all.first { $0.name == "Pont de l'Ascension" }!
        let status = SchoolHolidayRules.status(all, zone: "Zone C", now: iso("2027-05-07T10:00:00+02:00"), time: time)
        #expect(status == .inProgress(bridge, daysUntilReturn: nil))
        #expect(AdminFormat(time: time).holidayRange(bridge) == "Vendredi 7 mai")
    }

    @Test func recentlyEndedPeriodsFromTheWiderRequestAreIgnored() {
        let demo = DemoSchoolHolidayService.make(zone: "Zone C", time: time)
        // La Toussaint 2026, finie le 2 novembre, est encore dans la fenêtre de 60 jours de la requête.
        #expect(demo.first?.name == "Vacances de la Toussaint")
        let status = SchoolHolidayRules.status(demo, zone: "Zone C", now: iso("2026-12-08T10:00:00+01:00"), time: time)
        #expect(status.holiday?.name == "Vacances de Noël")
        let summer = SchoolHolidayRules.status(all, zone: "Zone C", now: iso("2028-08-20T10:00:00+02:00"), time: time)
        #expect(summer.holiday?.isStartOnly == true)
    }

    @Test func zoneDecidesWhichHolidaysCount() throws {
        let zoneA = try SchoolHolidayRules.parse(Data(SchoolHolidayFixtures.zoneA.utf8), time: time)
        let both = all + zoneA
        let now = iso("2027-01-10T10:00:00+01:00")
        #expect(SchoolHolidayRules.status(both, zone: "Zone C", now: now, time: time).holiday?.start == AdminTestData.day("2027-02-06"))
        #expect(SchoolHolidayRules.status(both, zone: "Zone A", now: now, time: time).holiday?.start == AdminTestData.day("2027-02-13"))
        #expect(SchoolHolidayRules.status(both, zone: "Zone B", now: now, time: time) == .none)
    }

    @Test func cardTexts() {
        let text = AdminFormat(time: time)
        #expect(text.holidayRange(all[0]) == "Du samedi 19 décembre au dimanche 3 janvier")
        #expect(text.holidayReturn(all[0]) == "Reprise lundi 4 janvier")
        #expect(text.holidayRange(all.first { $0.name == "Pont de l'Ascension" }!) == "Vendredi 7 mai")
        #expect(text.holidayRange(all.last!) == "À partir du mardi 4 juillet")
        #expect(text.countdown(0) == "Aujourd'hui")
        #expect(text.countdown(1) == "Demain")
        #expect(text.countdown(11) == "Dans 11 jours")
        #expect(text.day(AdminTestData.day("2027-01-04"), now: iso("2026-12-08T10:00:00+01:00")) == "4 janvier 2027")
        #expect(text.day(AdminTestData.day("2026-12-24"), now: iso("2026-12-08T10:00:00+01:00")) == "24 décembre")
    }
}

struct SchoolHolidayFetchPolicyTests {
    private let now = iso("2026-12-08T10:00:00+01:00")

    private func cache(zone: String = "Zone C", fetchedAgo: TimeInterval?, attemptAgo: TimeInterval?,
                       attemptZone: String = "Zone C") -> SchoolHolidayCache {
        var cache = SchoolHolidayCache()
        cache.zone = zone
        cache.fetchedAt = fetchedAgo.map { now.addingTimeInterval(-$0) }
        cache.lastAttempt = attemptAgo.map { now.addingTimeInterval(-$0) }
        cache.lastAttemptZone = attemptZone
        return cache
    }

    @Test func atMostOnceAWeek() {
        #expect(SchoolHolidayFetchPolicy.shouldFetch(cache: SchoolHolidayCache(), zone: "Zone C", now: now))
        #expect(!SchoolHolidayFetchPolicy.shouldFetch(cache: cache(fetchedAgo: 3 * 86_400, attemptAgo: 3 * 86_400), zone: "Zone C", now: now))
        #expect(!SchoolHolidayFetchPolicy.shouldFetch(cache: cache(fetchedAgo: 6.9 * 86_400, attemptAgo: 6.9 * 86_400), zone: "Zone C", now: now))
        #expect(SchoolHolidayFetchPolicy.shouldFetch(cache: cache(fetchedAgo: 7 * 86_400, attemptAgo: 7 * 86_400), zone: "Zone C", now: now))
    }

    @Test func failuresWaitBeforeRetrying() {
        #expect(!SchoolHolidayFetchPolicy.shouldFetch(cache: cache(fetchedAgo: nil, attemptAgo: 3600), zone: "Zone C", now: now))
        #expect(SchoolHolidayFetchPolicy.shouldFetch(cache: cache(fetchedAgo: nil, attemptAgo: 7 * 3600), zone: "Zone C", now: now))
        #expect(!SchoolHolidayFetchPolicy.shouldFetch(cache: cache(fetchedAgo: 8 * 86_400, attemptAgo: 3600), zone: "Zone C", now: now))
    }

    @Test func changingZoneFetchesAtOnceButOnlyOnce() {
        let fresh = cache(fetchedAgo: 3600, attemptAgo: 3600)
        #expect(SchoolHolidayFetchPolicy.shouldFetch(cache: fresh, zone: "Zone A", now: now))
        let triedA = cache(fetchedAgo: 3600, attemptAgo: 600, attemptZone: "Zone A")
        #expect(!SchoolHolidayFetchPolicy.shouldFetch(cache: triedA, zone: "Zone A", now: now))
    }

    @Test func clockGoingBackwardsDoesNotFreezeTheCache() {
        let future = cache(fetchedAgo: -86_400, attemptAgo: -86_400)
        #expect(SchoolHolidayFetchPolicy.shouldFetch(cache: future, zone: "Zone C", now: now))
    }

    @Test func onlyWhenTheLifePageIsWatched() {
        #expect(SchoolHolidayFetchPolicy.isWatched(page: .life, hasScreen: false, isBlackout: false, isGoodNight: false, isAbsent: false))
        #expect(!SchoolHolidayFetchPolicy.isWatched(page: .home, hasScreen: false, isBlackout: false, isGoodNight: false, isAbsent: false))
        #expect(!SchoolHolidayFetchPolicy.isWatched(page: .life, hasScreen: true, isBlackout: false, isGoodNight: false, isAbsent: false))
        #expect(!SchoolHolidayFetchPolicy.isWatched(page: .life, hasScreen: false, isBlackout: true, isGoodNight: false, isAbsent: false))
        #expect(!SchoolHolidayFetchPolicy.isWatched(page: .life, hasScreen: false, isBlackout: false, isGoodNight: true, isAbsent: false))
        #expect(!SchoolHolidayFetchPolicy.isWatched(page: .life, hasScreen: false, isBlackout: false, isGoodNight: false, isAbsent: true))
    }
}
