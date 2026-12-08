import Foundation
import Testing
@testable import Totem

/// Événements de test, à la façon d'EventKit (journée entière finie à 23:59:59).
enum AgendaFixtures {
    static let paris = TimeContext.paris
    static let perso = CalendarInfo(id: "perso", title: "Perso", colorHex: "#0A84FF", isWritable: true)
    static let lea = CalendarInfo(id: "lea", title: "Léa", colorHex: "#BF5AF2", isWritable: false)
    static let travail = CalendarInfo(id: "travail", title: "Travail", colorHex: "#FF453A", isWritable: true)

    static func timed(_ title: String?, _ start: String, minutes: Int, calendar: CalendarInfo = perso,
                      location: String? = nil, canceled: Bool = false, id: String? = nil) -> StoredEvent {
        let begin = iso(start)
        return StoredEvent(identifier: id ?? UUID().uuidString, title: title, start: begin,
                           end: begin.addingTimeInterval(Double(minutes) * 60), isAllDay: false, location: location,
                           calendarId: calendar.id, calendarTitle: calendar.title, colorHex: calendar.colorHex,
                           isCanceled: canceled)
    }

    /// Journée entière du jour `first` au jour `last` inclus (heure de Paris).
    static func allDay(_ title: String, _ first: String, _ last: String? = nil, calendar: CalendarInfo = perso) -> StoredEvent {
        let start = iso("\(first)T00:00:00+01:00")
        let lastDay = iso("\(last ?? first)T12:00:00+01:00")
        let end = paris.startOfDay(lastDay, offsetDays: 1).addingTimeInterval(-1)
        return StoredEvent(identifier: UUID().uuidString, title: title, start: paris.startOfDay(start), end: end,
                           isAllDay: true, location: nil, calendarId: calendar.id, calendarTitle: calendar.title,
                           colorHex: calendar.colorHex)
    }
}

@MainActor
struct AgendaWindowTests {
    let paris = TimeContext.paris
    let now = iso("2026-12-07T09:00:00Z")

    func service(_ events: [StoredEvent], settings: CalendarSettings = CalendarSettings(),
                 calendars: [CalendarInfo] = [AgendaFixtures.perso, AgendaFixtures.lea]) -> (LiveCalendarService, InMemoryEventStore) {
        let store = InMemoryEventStore(calendars: calendars, events: events)
        let service = LiveCalendarService(store: store, clock: TestClock(now), time: paris) { settings }
        return (service, store)
    }

    @Test func sevenDayWindowSortedAndFiltered() async {
        let (service, _) = service([
            AgendaFixtures.timed("Appel avec New York", "2026-12-10T16:00:00Z", minutes: 30),
            AgendaFixtures.timed("Réunion d'équipe", "2026-12-07T09:30:00Z", minutes: 60),
            AgendaFixtures.timed("Rendez-vous passé", "2026-12-07T07:00:00Z", minutes: 60),
            AgendaFixtures.timed("Livraison", "2026-12-08T18:00:00Z", minutes: 0),
            AgendaFixtures.timed("Dîner annulé", "2026-12-08T19:00:00Z", minutes: 120, canceled: true),
            AgendaFixtures.timed("Atelier en cours", "2026-12-07T08:00:00Z", minutes: 120),
            AgendaFixtures.timed("Appel avec Tokyo", "2026-12-09T09:00:00Z", minutes: 30),
            AgendaFixtures.timed("Séance de sport (avancée)", "2026-12-08T07:30:00Z", minutes: 60),
            AgendaFixtures.allDay("Collecte des encombrants", "2026-12-07"),
            AgendaFixtures.timed("Trop loin", "2026-12-14T09:00:00Z", minutes: 60),
        ])
        let events = await service.events(in: DateInterval(start: now, duration: 7 * 24 * 3600))
        #expect(events.map(\.title) == [
            "Collecte des encombrants", "Atelier en cours", "Réunion d'équipe", "Séance de sport (avancée)",
            "Livraison", "Appel avec Tokyo", "Appel avec New York",
        ])
        #expect(Set(events.map(\.id)).count == events.count)
        #expect(paris.iso8601(events[0].start) == "2026-12-07T00:00:00+01:00")
    }

    @Test func sameStartSortsByFrenchTitle() async {
        let (service, _) = service([
            AgendaFixtures.timed("Ensuite", "2026-12-07T10:00:00Z", minutes: 30),
            AgendaFixtures.timed("Écrire", "2026-12-07T10:00:00Z", minutes: 30),
            AgendaFixtures.timed("bêta", "2026-12-07T10:00:00Z", minutes: 30),
            AgendaFixtures.timed("Alpha", "2026-12-07T10:00:00Z", minutes: 30),
        ])
        let events = await service.events(in: DateInterval(start: now, duration: 24 * 3600))
        #expect(events.map(\.title) == ["Alpha", "bêta", "Écrire", "Ensuite"])
    }

    @Test func weeklyMeetingKeepsItsWallClockAcrossDaylightSaving() async {
        let now = iso("2027-03-22T07:00:00Z")
        let occurrences = [0, 7].map { offset -> StoredEvent in
            let day = paris.startOfDay(now, offsetDays: offset)
            let start = paris.date(on: day, at: WallClock(hour: 9, minute: 30))
            return StoredEvent(identifier: "hebdo", title: "Réunion", start: start, end: start.addingTimeInterval(3600),
                               isAllDay: false, location: nil, calendarId: "perso")
        }
        let store = InMemoryEventStore(calendars: [AgendaFixtures.perso], events: occurrences)
        let service = LiveCalendarService(store: store, clock: TestClock(now), time: paris) { CalendarSettings() }
        let events = await service.events(in: DateInterval(start: now, duration: 8 * 24 * 3600))
        #expect(events.map { paris.iso8601($0.start) } == ["2027-03-22T09:30:00+01:00", "2027-03-29T09:30:00+02:00"])
        #expect(events[0].id != events[1].id)
    }

    @Test func allDayEventsHaveAnExclusiveEndAtMidnight() async {
        var encombrants = AgendaFixtures.allDay("Encombrants", "2026-12-07")
        encombrants.end = encombrants.start
        let (service, _) = service([AgendaFixtures.allDay("Vacances", "2026-12-24", "2026-12-26"), encombrants])
        let events = await service.events(in: DateInterval(start: now, duration: 31 * 24 * 3600))
        let vacances = events.first { $0.title == "Vacances" }
        #expect(vacances.map { paris.iso8601($0.start) } == "2026-12-24T00:00:00+01:00")
        #expect(vacances.map { paris.iso8601($0.end) } == "2026-12-27T00:00:00+01:00")
        #expect(events.first { $0.title == "Encombrants" }.map { paris.iso8601($0.end) } == "2026-12-08T00:00:00+01:00")
    }

    @Test func multiDayEventStaysVisibleUntilItEnds() async {
        let (service, _) = service([AgendaFixtures.allDay("Vacances", "2026-12-05", "2026-12-08")])
        let events = await service.events(in: DateInterval(start: now, duration: 24 * 3600))
        #expect(events.map(\.title) == ["Vacances"])
    }

    @Test func emptyTitleAndLocationAreCleaned() async {
        let (service, _) = service([AgendaFixtures.timed("   ", "2026-12-07T10:00:00Z", minutes: 30, location: "  ")])
        let event = await service.events(in: DateInterval(start: now, duration: 3600 * 4)).first
        #expect(event?.title == "Sans titre")
        #expect(event?.location == nil)
    }

    @Test func homeShowsTodayAndTomorrowMorningWithThePartnerInHerColor() async {
        var settings = CalendarSettings()
        settings.partnerCalendarId = "lea"
        settings.partnerColorHex = "#FF9F0A"
        settings.visibleCalendarIds = ["perso"]
        let (service, _) = service([
            AgendaFixtures.timed("Fini ce matin", "2026-12-07T07:00:00Z", minutes: 30),
            AgendaFixtures.timed("Point projet", "2026-12-07T13:00:00Z", minutes: 45),
            AgendaFixtures.timed("Yoga", "2026-12-07T18:00:00Z", minutes: 60, calendar: AgendaFixtures.lea),
            AgendaFixtures.timed("Bureau", "2026-12-07T15:00:00Z", minutes: 60, calendar: AgendaFixtures.travail),
            AgendaFixtures.timed("Dentiste", "2026-12-08T07:45:00Z", minutes: 30),
            AgendaFixtures.timed("Déjeuner demain", "2026-12-08T11:30:00Z", minutes: 60),
            AgendaFixtures.allDay("Télétravail", "2026-12-08"),
        ], settings: settings, calendars: [AgendaFixtures.perso, AgendaFixtures.lea, AgendaFixtures.travail])
        await service.refresh()
        #expect(service.events.map(\.title) == ["Point projet", "Yoga", "Télétravail", "Dentiste"])
        let yoga = service.events.first { $0.title == "Yoga" }
        #expect(yoga?.isPartner == true)
        #expect(yoga?.colorHex == "#FF9F0A")
        #expect(service.events.first { $0.title == "Point projet" }?.isPartner == false)
        let split = AgendaRules.split(service.events, now: now, time: paris)
        #expect(split.today.map(\.title) == ["Point projet", "Yoga"])
        #expect(split.tomorrow.map(\.title) == ["Télétravail", "Dentiste"])
    }

    @Test func homeWindowEndsTomorrowAtNoonInParis() {
        let window = AgendaRules.homeInterval(now: iso("2026-03-28T20:00:00Z"), time: paris)
        #expect(paris.iso8601(window.end) == "2026-03-29T12:00:00+02:00")
    }

    @Test func withoutAccessNothingIsShown() async {
        let store = InMemoryEventStore(calendars: [AgendaFixtures.perso],
                                       events: [AgendaFixtures.timed("Secret", "2026-12-07T10:00:00Z", minutes: 30)],
                                       authorization: .denied)
        let service = LiveCalendarService(store: store, clock: TestClock(now), time: paris) { CalendarSettings() }
        await service.refresh()
        #expect(service.events.isEmpty)
        #expect(service.authorization == .denied)
        #expect(service.health.message != nil)
        await #expect(throws: CalendarError.self) {
            try await service.setStatus(.rtt, days: DateInterval(start: now, duration: 3600))
        }
    }

    @Test func requestingAccessLoadsTheAgenda() async {
        let store = InMemoryEventStore(calendars: [AgendaFixtures.perso],
                                       events: [AgendaFixtures.timed("Visible", "2026-12-07T10:00:00Z", minutes: 30)],
                                       authorization: .notDetermined)
        let service = LiveCalendarService(store: store, clock: TestClock(now), time: paris) { CalendarSettings() }
        await service.refresh()
        #expect(service.health == .notConfigured("Autoriser l'accès à l'agenda dans Totem."))
        await service.requestAccess()
        #expect(service.events.map(\.title) == ["Visible"])
        #expect(service.calendars.map(\.title) == ["Perso"])
    }

    @Test func storeChangesRefreshTheHome() async {
        let (service, store) = service([])
        await service.start()
        store.add(AgendaFixtures.timed("Ajouté sur l'iPhone", "2026-12-07T15:00:00Z", minutes: 30))
        for _ in 0..<500 where service.events.isEmpty {
            await Task.yield()
        }
        #expect(service.events.map(\.title) == ["Ajouté sur l'iPhone"])
        service.stop()
    }
}

@MainActor
struct DayStatusTests {
    let paris = TimeContext.paris
    let now = iso("2026-12-07T09:00:00Z")
    let totem = CalendarInfo(id: "totem", title: "Totem", colorHex: "#30D158", isWritable: true)

    func makeService(_ events: [StoredEvent], withTotem: Bool = true) -> (LiveCalendarService, InMemoryEventStore) {
        var calendars = [AgendaFixtures.perso, AgendaFixtures.lea]
        if withTotem { calendars.append(totem) }
        let store = InMemoryEventStore(calendars: calendars, events: events)
        var settings = CalendarSettings()
        settings.partnerCalendarId = "lea"
        let service = LiveCalendarService(store: store, clock: TestClock(now), time: paris) { settings }
        return (service, store)
    }

    var month: DateInterval { DateInterval(start: paris.startOfDay(now), duration: 31 * 24 * 3600) }

    @Test func exactTitlesInEveryCalendarButThePartners() async {
        let (service, _) = makeService([
            AgendaFixtures.allDay("RTT", "2026-12-11", calendar: totem),
            AgendaFixtures.allDay(" CP ", "2026-12-14", "2026-12-16"),
            AgendaFixtures.allDay("Limoges", "2026-12-18", calendar: AgendaFixtures.lea),
            AgendaFixtures.allDay("rtt", "2026-12-21"),
            AgendaFixtures.allDay("JTT posé", "2026-12-22"),
            AgendaFixtures.timed("CP", "2026-12-23T09:00:00Z", minutes: 60),
            AgendaFixtures.allDay("Limoges", "2026-12-28"),
        ])
        let statuses = await service.dayStatuses(in: month)
        // Titre exact sans tenir compte de la casse : « rtt » compte, « JTT posé » non.
        #expect(statuses.map(\.kind) == [.rtt, .cp, .rtt, .limoges])
        #expect(statuses.map(\.isOwnedByTotem) == [true, false, false, false])
        #expect(paris.iso8601(statuses[1].interval.start) == "2026-12-14T00:00:00+01:00")
        #expect(paris.iso8601(statuses[1].interval.end) == "2026-12-17T00:00:00+01:00")
        #expect(DayStatusRules.status(on: iso("2026-12-15T07:00:00+01:00"), in: statuses, time: paris)?.kind == .cp)
        #expect(DayStatusRules.status(on: iso("2026-12-17T07:00:00+01:00"), in: statuses, time: paris) == nil)
    }

    @Test func settingAStatusCreatesTheTotemCalendarAndAnAllDayEvent() async throws {
        let (service, store) = makeService([], withTotem: false)
        let day = paris.dayInterval(containing: iso("2026-12-11T10:00:00+01:00"))
        try await service.setStatus(.rtt, days: day)
        #expect(store.calendars().contains { $0.title == "Totem" && $0.isWritable })
        let created = store.storedEvents.first
        #expect(created?.title == "RTT")
        #expect(created?.isAllDay == true)
        let statuses = await service.dayStatuses(in: month)
        #expect(statuses.count == 1)
        #expect(statuses.first?.interval == day)
        #expect(statuses.first?.isOwnedByTotem == true)

        try await service.setStatus(.rtt, days: day)
        #expect(store.storedEvents.count == 1)
    }

    @Test func aPeriodAcrossDaylightSavingCoversWholeDays() async throws {
        let (service, _) = makeService([])
        let period = DayStatusRules.days(from: iso("2026-03-28T10:00:00+01:00"), through: iso("2026-03-30T10:00:00+02:00"),
                                         time: paris)
        try await service.setStatus(.cp, days: period)
        let statuses = await service.dayStatuses(in: DateInterval(start: iso("2026-03-01T00:00:00+01:00"), duration: 40 * 86400))
        #expect(statuses.map { paris.iso8601($0.interval.start) } == ["2026-03-28T00:00:00+01:00"])
        #expect(statuses.map { paris.iso8601($0.interval.end) } == ["2026-03-31T00:00:00+02:00"])
        for day in ["2026-03-28", "2026-03-29", "2026-03-30"] {
            #expect(DayStatusRules.status(on: iso("\(day)T08:00:00Z"), in: statuses, time: paris)?.kind == .cp)
        }
        #expect(DayStatusRules.status(on: iso("2026-03-31T08:00:00Z"), in: statuses, time: paris) == nil)
    }

    @Test func removingOnlyTouchesTheTotemCalendar() async throws {
        let (service, store) = makeService([
            AgendaFixtures.allDay("RTT", "2026-12-11", calendar: totem),
            AgendaFixtures.allDay("RTT", "2026-12-11"),
        ])
        let statuses = await service.dayStatuses(in: month)
        #expect(statuses.count == 2)
        let foreign = try #require(statuses.first { !$0.isOwnedByTotem })
        await #expect(throws: CalendarError.self) { try await service.removeStatus(foreign) }
        let owned = try #require(statuses.first { $0.isOwnedByTotem })
        try await service.removeStatus(owned)
        #expect(store.storedEvents.map(\.calendarId) == ["perso"])
    }

    @Test func aForgedOwnershipCannotDeleteAnotherCalendarsEvent() async throws {
        let (service, store) = makeService([AgendaFixtures.allDay("CP", "2026-12-11")])
        var status = try #require(await service.dayStatuses(in: month).first)
        status.isOwnedByTotem = true
        try await service.removeStatus(status)
        #expect(store.storedEvents.count == 1)
    }

    @Test func wholeDaysRoundUpPartialDays() {
        let interval = DayStatusRules.wholeDays(DateInterval(start: iso("2026-12-07T10:00:00+01:00"), duration: 3600), time: paris)
        #expect(paris.iso8601(interval.start) == "2026-12-07T00:00:00+01:00")
        #expect(paris.iso8601(interval.end) == "2026-12-08T00:00:00+01:00")
        let reversed = DayStatusRules.days(from: iso("2026-12-09T10:00:00+01:00"), through: iso("2026-12-07T10:00:00+01:00"), time: paris)
        #expect(reversed.duration == 3 * 86400)
    }

    @Test func statusDaysText() {
        let format = FrenchFormat.paris
        let single = paris.dayInterval(containing: iso("2026-12-11T10:00:00+01:00"))
        #expect(DayStatusRules.daysText(single, format: format) == "Vendredi 11 décembre")
        let period = DayStatusRules.days(from: iso("2026-12-14T10:00:00+01:00"), through: iso("2026-12-16T10:00:00+01:00"),
                                         time: paris)
        #expect(DayStatusRules.daysText(period, format: format) == "Du lundi 14 décembre au mercredi 16 décembre")
    }

    @Test func demoHasThePartnerAndAStatus() async {
        let demo = DemoCalendarService(clock: TestClock(now), time: paris)
        await demo.refresh()
        #expect(demo.mode == .demo)
        #expect(demo.events.contains { $0.isPartner })
        let statuses = await demo.dayStatuses(in: month)
        #expect(statuses.contains { $0.kind == .rtt && $0.isOwnedByTotem })
    }

    @Test func demoAgendaFollowsTheNewDay() async throws {
        let clock = TestClock(now)
        let demo = DemoCalendarService(clock: clock, time: paris)
        try await demo.setStatus(.cp, days: paris.dayInterval(containing: now.addingTimeInterval(3 * 86_400)))
        clock.advance(by: 86_400)
        await demo.refresh()
        let today = paris.dayInterval(containing: clock.now)
        #expect(demo.events.contains { $0.title == "Télétravail" && $0.start == today.start })
        #expect(demo.events.filter { $0.title == "Point projet" }.count == 1)
        let statuses = await demo.dayStatuses(in: DateInterval(start: today.start, duration: 30 * 86_400))
        #expect(statuses.filter { $0.kind == .rtt }.count == 1)
        #expect(statuses.contains { $0.kind == .cp })
    }
}

struct AgendaHomeOrderTests {
    private func event(_ title: String, _ start: String, _ end: String, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(id: title, title: title, start: iso(start), end: iso(end), isAllDay: allDay, location: nil,
                      calendarId: "perso", calendarTitle: nil, colorHex: nil)
    }

    @Test func theOngoingEventComesBeforeAllDayEventsAndTheRestFollows() {
        let now = iso("2026-12-07T19:30:00+01:00")
        let events = [
            event("Télétravail", "2026-12-07T00:00:00+01:00", "2026-12-08T00:00:00+01:00", allDay: true),
            event("Yoga", "2026-12-07T19:00:00+01:00", "2026-12-07T20:00:00+01:00"),
            event("Dîner", "2026-12-07T20:30:00+01:00", "2026-12-07T22:00:00+01:00"),
        ]
        #expect(AgendaRules.homeOrder(events, now: now).map(\.title) == ["Yoga", "Télétravail", "Dîner"])
        #expect(AgendaRules.homeOrder(events, now: iso("2026-12-07T18:00:00+01:00")).map(\.title)
                == ["Télétravail", "Yoga", "Dîner"])
    }
}
