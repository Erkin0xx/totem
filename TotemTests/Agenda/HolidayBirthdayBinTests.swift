import Foundation
import Testing
@testable import Totem

struct HolidayRulesTests {
    let paris = TimeContext.paris

    @Test(arguments: [
        (2000, 4, 23), (2019, 4, 21), (2024, 3, 31), (2025, 4, 20), (2026, 4, 5), (2027, 3, 28), (2038, 4, 25), (2285, 3, 22),
    ])
    func easterSunday(year: Int, month: Int, day: Int) {
        let easter = HolidayRules.easterSunday(year: year)
        #expect(easter.month == month)
        #expect(easter.day == day)
    }

    @Test func movableFeastsFollowEaster() {
        let expected: [Int: [String]] = [
            2025: ["2025-04-21", "2025-05-29", "2025-06-09"],
            2026: ["2026-04-06", "2026-05-14", "2026-05-25"],
            2027: ["2027-03-29", "2027-05-06", "2027-05-17"],
        ]
        for (year, dates) in expected {
            let holidays = HolidayRules.computed(year: year, time: paris)
            #expect(holidays.count == 11)
            let movable = holidays.filter { ["Lundi de Pâques", "Ascension", "Lundi de Pentecôte"].contains($0.name) }
            #expect(movable.map { String(paris.iso8601($0.date).prefix(10)) } == dates)
            #expect(holidays.allSatisfy { $0.date == paris.startOfDay($0.date) })
        }
    }

    @Test func fixedDates() {
        let days = HolidayRules.computed(year: 2026, time: paris).map { String(paris.iso8601($0.date).prefix(10)) }
        for day in ["2026-01-01", "2026-05-01", "2026-05-08", "2026-07-14", "2026-08-15", "2026-11-01", "2026-11-11", "2026-12-25"] {
            #expect(days.contains(day))
        }
    }

    @Test func apiResponseIsGroupedByYear() throws {
        let json = #"{"2026-01-01":"1er janvier","2026-04-06":"Lundi de Pâques","2027-01-01":"1er janvier","n'importe":"quoi"}"#
        let years = try HolidayRules.parseAPI(Data(json.utf8), time: paris)
        #expect(years[2026]?.map(\.name) == ["1er janvier", "Lundi de Pâques"])
        #expect(years[2027]?.count == 1)
        #expect(years[2026]?.first?.date == iso("2026-01-01T00:00:00+01:00"))
    }
}

@MainActor
struct LiveHolidayServiceTests {
    let clock = TestClock(iso("2026-12-07T09:00:00Z"))
    let store = InMemoryLocalStore()
    nonisolated static let api = """
    {"2026-01-01":"1er janvier","2026-04-06":"Lundi de Pâques","2026-05-01":"1er mai","2026-05-08":"8 mai",
    "2026-05-14":"Ascension","2026-05-25":"Lundi de Pentecôte","2026-07-14":"14 juillet","2026-08-15":"Assomption",
    "2026-11-01":"Toussaint","2026-11-11":"11 novembre","2026-12-25":"Jour de Noël","2027-01-01":"1er janvier"}
    """

    func makeService(_ transport: StubTransport) -> LiveHolidayService {
        LiveHolidayService(transport: transport, clock: clock, time: .paris, store: store)
    }

    @Test func apiIsCachedPerYear() async {
        let transport = StubTransport { _ in (200, Self.api) }
        let service = makeService(transport)
        #expect(await service.isHoliday(iso("2026-04-06T10:00:00+02:00")))
        #expect(await !service.isHoliday(iso("2026-04-07T10:00:00+02:00")))
        #expect(await service.holidays(year: 2026).count == 11)
        #expect(transport.callCount == 1)
        #expect(transport.requests.first?.url?.absoluteString == "https://calendrier.api.gouv.fr/jours-feries/metropole.json")

        let restarted = makeService(StubTransport { _ in throw HTTPError.offline })
        #expect(await restarted.isHoliday(iso("2026-12-25T08:00:00+01:00")))
    }

    @Test func offlineFallsBackToTheComputedCalendarAndWaitsBeforeRetrying() async {
        let transport = StubTransport { _ in throw HTTPError.offline }
        let service = makeService(transport)
        #expect(await service.isHoliday(iso("2026-05-14T09:00:00+02:00")))
        #expect(await !service.isHoliday(iso("2026-05-13T09:00:00+02:00")))
        #expect(await service.isHoliday(iso("2027-05-17T09:00:00+02:00")))
        #expect(transport.callCount == 1)
        #expect(service.health == .degraded("Jours fériés calculés localement."))

        clock.advance(by: LiveHolidayService.failureBackoff + 1)
        transport.respond { _ in (200, Self.api) }
        #expect(await service.isHoliday(iso("2026-08-15T09:00:00+02:00")))
        #expect(transport.callCount == 2)
        #expect(service.health == .ok)
    }

    @Test func yearMissingFromTheAPIUsesTheComputation() async {
        let transport = StubTransport { _ in (200, Self.api) }
        let service = makeService(transport)
        let holidays = await service.holidays(year: 2031)
        #expect(holidays.count == 11)
        #expect(await service.holidays(year: 2031).count == 11)
        #expect(await service.isHoliday(iso("2040-12-25T09:00:00+01:00")))
        #expect(transport.callCount == 1)
    }

    @Test func oldCacheIsRefreshed() async {
        let transport = StubTransport { _ in (200, Self.api) }
        let service = makeService(transport)
        _ = await service.holidays(year: 2026)
        clock.advance(by: LiveHolidayService.maxAge + 1)
        _ = await service.holidays(year: 2026)
        #expect(transport.callCount == 2)
    }
}

struct BirthdayRulesTests {
    let paris = TimeContext.paris
    let now = iso("2026-12-07T10:00:00+01:00")

    @Test func threeNextBirthdaysWithAge() {
        let contacts = [
            ContactBirthday(id: "d", name: "Damien", month: 12, day: 6, year: 1980),
            ContactBirthday(id: "a", name: "Alice", month: 12, day: 7, year: nil),
            ContactBirthday(id: "e", name: "Emma", month: 1, day: 1, year: nil),
            ContactBirthday(id: "b", name: "Bruno", month: 12, day: 8, year: 1990),
            ContactBirthday(id: "c", name: "Claire", month: 2, day: 29, year: 1992),
        ]
        let upcoming = BirthdayRules.upcoming(contacts, now: now, time: paris)
        #expect(upcoming.map(\.name) == ["Alice", "Bruno", "Emma"])
        #expect(upcoming.map(\.age) == [nil, 36, nil])
        #expect(paris.iso8601(upcoming[0].date) == "2026-12-07T00:00:00+01:00")
        #expect(FrenchFormat.paris.relativeDay(upcoming[0].date, now: now) == "Aujourd'hui")
        #expect(FrenchFormat.paris.relativeDay(upcoming[1].date, now: now) == "Demain")

        let all = BirthdayRules.upcoming(contacts, now: now, time: paris, limit: 10)
        #expect(all.last?.name == "Damien")
        #expect(all.last.map { paris.iso8601($0.date) } == "2027-12-06T00:00:00+01:00")
        #expect(all.last?.age == 47)
    }

    @Test func theBandGetsEveryBirthdayOfItsDaysWithoutTheLimitOfThree() {
        // Cinq anniversaires dans les quatorze jours, dont deux la deuxième semaine ; le quinzième jour n'y est pas.
        let contacts = [
            ContactBirthday(id: "a", name: "Alice", month: 12, day: 7, year: nil),
            ContactBirthday(id: "b", name: "Bruno", month: 12, day: 8, year: nil),
            ContactBirthday(id: "c", name: "Chloé", month: 12, day: 9, year: nil),
            ContactBirthday(id: "d", name: "Damien", month: 12, day: 15, year: nil),
            ContactBirthday(id: "e", name: "Emma", month: 12, day: 20, year: nil),
            ContactBirthday(id: "f", name: "Fanny", month: 12, day: 21, year: nil),
        ]
        #expect(BirthdayRules.upcoming(contacts, now: now, time: paris).count == 3)
        let band = BirthdayRules.upcoming(contacts, now: now, time: paris, withinDays: AgendaWeekRules.dayCount)
        #expect(band.map(\.name) == ["Alice", "Bruno", "Chloé", "Damien", "Emma"])
    }

    @Test func leapDayIsCelebratedOnTheTwentyEighthOtherwise() {
        let claire = [ContactBirthday(id: "c", name: "Claire", month: 2, day: 29, year: 1992)]
        let nonLeap = BirthdayRules.upcoming(claire, now: now, time: paris)
        #expect(nonLeap.map { paris.iso8601($0.date) } == ["2027-02-28T00:00:00+01:00"])
        #expect(nonLeap.first?.age == 35)
        let leap = BirthdayRules.upcoming(claire, now: iso("2028-01-10T10:00:00+01:00"), time: paris)
        #expect(leap.map { paris.iso8601($0.date) } == ["2028-02-29T00:00:00+01:00"])
        #expect(leap.first?.age == 36)
    }

    @Test func yearlessMarkerAndInvalidDates() {
        let contacts = [
            ContactBirthday(id: "x", name: "Sans année", month: 12, day: 10, year: 1604),
            ContactBirthday(id: "y", name: "Invalide", month: 13, day: 1, year: 1990),
            ContactBirthday(id: "z", name: "Trente et un", month: 4, day: 31, year: nil),
        ]
        let upcoming = BirthdayRules.upcoming(contacts, now: now, time: paris)
        #expect(upcoming.map(\.name) == ["Sans année"])
        #expect(upcoming.first?.age == nil)
    }

    @Test func sameDaySortsByName() {
        let contacts = [
            ContactBirthday(id: "2", name: "Zoé", month: 12, day: 9),
            ContactBirthday(id: "1", name: "Élodie", month: 12, day: 9),
        ]
        #expect(BirthdayRules.upcoming(contacts, now: now, time: paris).map(\.name) == ["Élodie", "Zoé"])
    }
}

private struct FixedBirthdays: BirthdaySource {
    var status: ContactsAuthorization
    var list: [ContactBirthday]

    func authorization() -> ContactsAuthorization { status }
    func requestAccess() async -> Bool { status == .authorized }
    func birthdays() async throws -> [ContactBirthday] { list }
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}

/// Carnet modifiable de l'extérieur, qui signale ses changements comme le fait Contacts.
private final class EditableBirthdays: BirthdaySource, @unchecked Sendable {
    private let lock = NSLock()
    private var list: [ContactBirthday]
    private let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init(_ list: [ContactBirthday]) {
        self.list = list
        (stream, continuation) = AsyncStream<Void>.makeStream()
    }

    func replace(with list: [ContactBirthday]) {
        lock.withLock { self.list = list }
        continuation.yield()
    }

    func authorization() -> ContactsAuthorization { .authorized }
    func requestAccess() async -> Bool { true }
    func birthdays() async throws -> [ContactBirthday] { lock.withLock { list } }
    func changes() -> AsyncStream<Void> { stream }
}

@MainActor
struct LiveContactsServiceTests {
    let clock = TestClock(iso("2026-12-07T23:30:00+01:00"))

    @Test func birthdaysMoveFromTomorrowToTodayAtMidnight() async {
        let source = FixedBirthdays(status: .authorized, list: [
            ContactBirthday(id: "m", name: "Maman", month: 12, day: 8, year: 1965),
        ])
        let service = LiveContactsService(source: source, clock: clock, time: .paris)
        await service.refresh()
        #expect(service.health == .ok)
        let first = service.upcomingBirthdays.first
        #expect(first.map { FrenchFormat.paris.relativeDay($0.date, now: clock.now) } == "Demain")
        clock.advance(by: 3600)
        let second = service.upcomingBirthdays.first
        #expect(second.map { FrenchFormat.paris.relativeDay($0.date, now: clock.now) } == "Aujourd'hui")
        #expect(second?.age == 61)
    }

    @Test func addressBookChangesAreReread() async {
        let source = EditableBirthdays([ContactBirthday(id: "m", name: "Maman", month: 12, day: 8, year: 1965)])
        let service = LiveContactsService(source: source, clock: clock, time: .paris)
        await service.refresh()
        #expect(service.upcomingBirthdays.map(\.name) == ["Maman"])

        source.replace(with: [
            ContactBirthday(id: "m", name: "Maman", month: 12, day: 8, year: 1965),
            ContactBirthday(id: "p", name: "Papa", month: 12, day: 9, year: 1963),
        ])
        for _ in 0..<1000 where service.upcomingBirthdays.count < 2 {
            await Task.yield()
        }
        #expect(service.upcomingBirthdays.map(\.name) == ["Maman", "Papa"])
    }

    @Test func deniedAccessIsReported() async {
        let service = LiveContactsService(source: FixedBirthdays(status: .denied, list: []), clock: clock, time: .paris)
        await service.refresh()
        #expect(service.upcomingBirthdays.isEmpty)
        #expect(service.health.message != nil)
    }

    @MainActor
    @Test func demoHasTodayAndTomorrow() {
        let demo = DemoContactsService(clock: clock, time: .paris)
        let labels = demo.upcomingBirthdays.map { FrenchFormat.paris.relativeDay($0.date, now: clock.now) }
        #expect(labels.prefix(2) == ["Aujourd'hui", "Demain"])
        #expect(demo.upcomingBirthdays.count == 3)
    }
}

struct BinRulesTests {
    let paris = TimeContext.paris
    var settings = BinSettings()

    @Test func reminderFromTheEveBeforeUntilNoon() {
        // Lundi 7 décembre 2026 ; collecte du bac vert le mardi.
        #expect(BinRules.reminder(settings, now: iso("2026-12-07T17:59:00+01:00"), time: paris) == nil)
        let evening = BinRules.reminder(settings, now: iso("2026-12-07T18:00:00+01:00"), time: paris)
        #expect(evening?.title == "Bac vert")
        #expect(evening?.isCollectionToday == false)
        #expect(evening?.collectionDay == iso("2026-12-08T00:00:00+01:00"))
        let morning = BinRules.reminder(settings, now: iso("2026-12-08T11:59:00+01:00"), time: paris)
        #expect(morning?.isCollectionToday == true)
        #expect(BinRules.reminder(settings, now: iso("2026-12-08T12:00:00+01:00"), time: paris) == nil)
        #expect(BinRules.reminder(settings, now: iso("2026-12-09T20:00:00+01:00"), time: paris)?.title == "Bac jaune")
    }

    @Test func doneHidesTheReminderAndPurgesPastDays() throws {
        var settings = BinSettings()
        let now = iso("2026-12-07T19:00:00+01:00")
        settings.doneCollectionDays = [iso("2026-12-03T00:00:00+01:00"), iso("2026-11-26T00:00:00+01:00")]
        let reminder = try #require(BinRules.reminder(settings, now: now, time: paris))
        settings.doneCollectionDays = BinRules.markingDone(reminder.collectionDay, in: settings, now: now, time: paris)
        #expect(settings.doneCollectionDays == [iso("2026-12-08T00:00:00+01:00")])
        #expect(BinRules.reminder(settings, now: now, time: paris) == nil)
        #expect(BinRules.reminder(settings, now: iso("2026-12-08T09:00:00+01:00"), time: paris) == nil)
        #expect(BinRules.reminder(settings, now: iso("2026-12-09T18:30:00+01:00"), time: paris) != nil)
    }

    @Test func twoBinsTheSameDay() {
        var settings = BinSettings()
        settings.rules.append(BinRule(weekday: .tuesday, label: "Bac à verre", colorHex: "#0A84FF"))
        let reminder = BinRules.reminder(settings, now: iso("2026-12-07T21:00:00+01:00"), time: paris)
        #expect(reminder?.title == "Bac vert et bac à verre")
    }

    @Test func springForward() {
        var settings = BinSettings()
        settings.rules = [BinRule(weekday: .sunday, label: "Bac vert", colorHex: "#30D158")]
        // Samedi 28 mars 2026 18:00 (UTC+1), dimanche 29 mars 12:00 (UTC+2).
        #expect(BinRules.reminder(settings, now: iso("2026-03-28T16:59:00Z"), time: paris) == nil)
        #expect(BinRules.reminder(settings, now: iso("2026-03-28T17:00:00Z"), time: paris) != nil)
        #expect(BinRules.reminder(settings, now: iso("2026-03-29T09:59:00Z"), time: paris) != nil)
        #expect(BinRules.reminder(settings, now: iso("2026-03-29T10:00:00Z"), time: paris) == nil)
    }

    @Test func fallBack() {
        var settings = BinSettings()
        settings.rules = [BinRule(weekday: .sunday, label: "Bac vert", colorHex: "#30D158")]
        // Samedi 24 octobre 2026 18:00 (UTC+2), dimanche 25 octobre 12:00 (UTC+1).
        #expect(BinRules.reminder(settings, now: iso("2026-10-24T15:59:00Z"), time: paris) == nil)
        #expect(BinRules.reminder(settings, now: iso("2026-10-24T16:00:00Z"), time: paris) != nil)
        #expect(BinRules.reminder(settings, now: iso("2026-10-25T10:59:00Z"), time: paris) != nil)
        #expect(BinRules.reminder(settings, now: iso("2026-10-25T11:00:00Z"), time: paris) == nil)
    }

    @Test func earlyReminderTimeStillShowsTodaysCollectionFirst() {
        var settings = BinSettings()
        settings.reminderTime = WallClock(hour: 9, minute: 0)
        settings.rules = [
            BinRule(weekday: .tuesday, label: "Bac vert", colorHex: "#30D158"),
            BinRule(weekday: .wednesday, label: "Bac jaune", colorHex: "#FFD60A"),
        ]
        let reminder = BinRules.reminder(settings, now: iso("2026-12-08T10:00:00+01:00"), time: paris)
        #expect(reminder?.title == "Bac vert")
        #expect(BinRules.reminder(settings, now: iso("2026-12-08T12:30:00+01:00"), time: paris)?.title == "Bac jaune")
    }
}
