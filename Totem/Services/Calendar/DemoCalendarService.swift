import Foundation

@MainActor
@Observable
final class DemoCalendarService: CalendarService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    let authorization = CalendarAuthorization.fullAccess
    private(set) var events: [CalendarEvent] = []
    let calendars = [
        CalendarInfo(id: "demo-perso", title: "Perso", colorHex: "#0A84FF", isWritable: true),
        CalendarInfo(id: "demo-copine", title: "Léa", colorHex: "#FF9F0A", isWritable: false),
        CalendarInfo(id: "demo-totem", title: "Totem", colorHex: "#30D158", isWritable: true),
    ]

    private var allEvents: [CalendarEvent] = []
    private var statuses: [DayStatus] = []
    private let clock: any AppClock
    private let time: TimeContext

    init(clock: any AppClock, time: TimeContext) {
        self.clock = clock
        self.time = time
        seed()
    }

    func start() async { await refresh() }
    func stop() {}
    func requestAccess() async {}

    func refresh() async {
        let now = clock.now
        let end = time.date(on: time.startOfDay(now, offsetDays: 1), at: WallClock(hour: 12, minute: 0))
        events = await events(in: DateInterval(start: now, end: end))
    }

    func events(in interval: DateInterval) async -> [CalendarEvent] {
        allEvents
            .filter { $0.start < interval.end && ($0.end > interval.start || ($0.start == $0.end && $0.start >= interval.start)) }
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    func dayStatuses(in interval: DateInterval) async -> [DayStatus] {
        statuses.filter { $0.interval.intersects(interval) && $0.interval.end > interval.start }
    }

    func setStatus(_ kind: DayStatusKind, days: DateInterval) async throws {
        statuses.append(DayStatus(id: UUID().uuidString, kind: kind, interval: days, isOwnedByTotem: true))
        allEvents.append(CalendarEvent(id: "status-\(statuses.count)", title: kind.title, start: days.start, end: days.end,
                                       isAllDay: true, calendarId: "demo-totem", calendarTitle: "Totem", colorHex: "#30D158"))
        await refresh()
    }

    func removeStatus(_ status: DayStatus) async throws {
        guard status.isOwnedByTotem else { throw CalendarError.notOwnedByTotem }
        statuses.removeAll { $0.id == status.id }
        allEvents.removeAll { $0.calendarId == "demo-totem" && $0.title == status.kind.title && $0.start == status.interval.start }
        await refresh()
    }

    private func seed() {
        let today = time.startOfDay(clock.now)
        func at(_ dayOffset: Int, _ hour: Int, _ minute: Int) -> Date {
            time.date(on: time.startOfDay(today, offsetDays: dayOffset), at: WallClock(hour: hour, minute: minute))
        }
        func allDay(_ dayOffset: Int) -> DateInterval {
            DateInterval(start: time.startOfDay(today, offsetDays: dayOffset), end: time.startOfDay(today, offsetDays: dayOffset + 1))
        }
        let perso = calendars[0], copine = calendars[1]
        func event(_ id: String, _ title: String, _ start: Date, minutes: Int, location: String? = nil, partner: Bool = false) -> CalendarEvent {
            let calendar = partner ? copine : perso
            return CalendarEvent(id: id, title: title, start: start, end: start.addingTimeInterval(Double(minutes) * 60),
                                 isAllDay: false, location: location, calendarId: calendar.id, calendarTitle: calendar.title,
                                 colorHex: calendar.colorHex, isPartner: partner)
        }
        let homeOffice = allDay(0)
        allEvents = [
            CalendarEvent(id: "demo-1", title: "Télétravail", start: homeOffice.start, end: homeOffice.end, isAllDay: true,
                          calendarId: perso.id, calendarTitle: perso.title, colorHex: perso.colorHex),
            event("demo-6", "Point projet", at(0, 14, 0), minutes: 45, location: "Visio"),
            event("demo-7", "Yoga", at(0, 19, 0), minutes: 60, location: "Studio Carmes", partner: true),
            event("demo-2", "Réunion d'équipe", at(1, 9, 30), minutes: 60, location: "Salle Garonne"),
            event("demo-8", "Dentiste", at(1, 8, 45), minutes: 30, partner: true),
            event("demo-3", "Déjeuner en ville", at(2, 12, 30), minutes: 90, location: "Centre-ville"),
            event("demo-5", "Séance de sport", at(4, 18, 30), minutes: 60, location: "Salle de sport"),
        ]
        let encombrants = allDay(3)
        allEvents.append(CalendarEvent(id: "demo-4", title: "Collecte des encombrants", start: encombrants.start,
                                       end: encombrants.end, isAllDay: true, calendarId: perso.id,
                                       calendarTitle: perso.title, colorHex: perso.colorHex))
        let rtt = allDay(5)
        statuses = [DayStatus(id: "demo-status-rtt", kind: .rtt, interval: rtt, isOwnedByTotem: true)]
        allEvents.append(CalendarEvent(id: "demo-rtt", title: "RTT", start: rtt.start, end: rtt.end, isAllDay: true,
                                       calendarId: "demo-totem", calendarTitle: "Totem", colorHex: "#30D158"))
    }
}
