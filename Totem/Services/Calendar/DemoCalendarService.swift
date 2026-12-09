import Foundation

/// Démo : la logique réelle sur un magasin en mémoire, avec l'agenda de la référence web,
/// le calendrier de sa copine (« Léa ») et un RTT posé par Totem.
@MainActor
final class DemoCalendarService: LiveCalendarService {
    static let partnerCalendarId = "demo-copine"
    static let seedPrefix = "demo-"

    private let memory: InMemoryEventStore
    private let seedTime: TimeContext
    private var seededDay: Date

    init(clock: any AppClock, time: TimeContext, settings: (@MainActor () -> CalendarSettings)? = nil) {
        let now = clock.now
        let store = InMemoryEventStore(calendars: Self.calendars, events: Self.seed(now: now, time: time))
        memory = store
        seedTime = time
        seededDay = time.startOfDay(now)
        super.init(store: store, mode: .demo, clock: clock, time: time) {
            var value = settings?() ?? CalendarSettings()
            value.partnerCalendarId = Self.effectivePartner(value.partnerCalendarId)
            return value
        }
    }

    /// La borne tourne des semaines : l'agenda de démo est reconstruit autour du nouveau jour, les statuts
    /// posés depuis la feuille sont gardés.
    override func willRead(now: Date) {
        let today = seedTime.startOfDay(now)
        guard today != seededDay else { return }
        seededDay = today
        for event in memory.storedEvents where event.identifier.hasPrefix(Self.seedPrefix) {
            try? memory.removeEvent(identifier: event.identifier)
        }
        Self.seed(now: now, time: seedTime).forEach(memory.add)
    }

    /// Un calendrier réel enregistré dans les Réglages n'existe pas en démo : Léa le remplace.
    static func effectivePartner(_ id: String?) -> String {
        guard let id, calendars.contains(where: { $0.id == id }) else { return partnerCalendarId }
        return id
    }

    static let calendars = [
        CalendarInfo(id: "demo-perso", title: "Perso", colorHex: "#0A84FF", isWritable: true),
        CalendarInfo(id: partnerCalendarId, title: "Léa", colorHex: "#FF9F0A", isWritable: false),
        CalendarInfo(id: "demo-totem", title: "Totem", colorHex: "#30D158", isWritable: true),
    ]

    static func seed(now: Date, time: TimeContext) -> [StoredEvent] {
        let today = time.startOfDay(now)
        func at(_ dayOffset: Int, _ hour: Int, _ minute: Int) -> Date {
            time.date(on: time.startOfDay(today, offsetDays: dayOffset), at: WallClock(hour: hour, minute: minute))
        }
        func timed(_ id: String, _ title: String, _ start: Date, minutes: Int, location: String? = nil,
                   calendar: CalendarInfo = calendars[0]) -> StoredEvent {
            StoredEvent(identifier: id, title: title, start: start, end: start.addingTimeInterval(Double(minutes) * 60),
                        isAllDay: false, location: location, calendarId: calendar.id, calendarTitle: calendar.title,
                        colorHex: calendar.colorHex)
        }
        func allDay(_ id: String, _ title: String, _ dayOffset: Int, calendar: CalendarInfo = calendars[0]) -> StoredEvent {
            let start = time.startOfDay(today, offsetDays: dayOffset)
            return StoredEvent(identifier: id, title: title, start: start,
                               end: time.startOfDay(start, offsetDays: 1).addingTimeInterval(-1), isAllDay: true,
                               location: nil, calendarId: calendar.id, calendarTitle: calendar.title,
                               colorHex: calendar.colorHex)
        }
        let partner = calendars[1]
        return [
            allDay("demo-1", "Télétravail", 0),
            timed("demo-6", "Point projet", at(0, 14, 0), minutes: 45, location: "Visio"),
            timed("demo-9", "Appel banque", at(0, 17, 30), minutes: 20),
            timed("demo-7", "Yoga", at(0, 19, 0), minutes: 60, location: "Studio Carmes", calendar: partner),
            timed("demo-8", "Dentiste", at(1, 8, 45), minutes: 30, calendar: partner),
            timed("demo-2", "Réunion d'équipe", at(1, 9, 30), minutes: 60, location: "Salle Garonne"),
            timed("demo-3", "Déjeuner en ville", at(2, 12, 30), minutes: 90, location: "Centre-ville"),
            allDay("demo-4", "Collecte des encombrants", 3),
            timed("demo-5", "Séance de sport", at(4, 18, 30), minutes: 60, location: "Salle de sport"),
            allDay("demo-jtt", DayStatusKind.jtt.title, 2, calendar: calendars[2]),
            timed("demo-10", "Kiné", at(3, 18, 0), minutes: 45, calendar: partner),
            allDay("demo-rtt", DayStatusKind.rtt.title, 5, calendar: calendars[2]),
            allDay("demo-limoges", DayStatusKind.limoges.title, 11, calendar: calendars[2]),
        ]
    }
}
