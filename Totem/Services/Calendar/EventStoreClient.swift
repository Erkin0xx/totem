import Foundation

/// Magasin d'événements derrière l'agenda : EventKit sur l'iPad, en mémoire pour la démo et les tests.
/// Toute la logique (fenêtre, tri, statuts) vit dans `LiveCalendarService` et `Core/Calendar`.
@MainActor
protocol EventStoreClient: AnyObject {
    var authorization: CalendarAuthorization { get }
    func requestFullAccess() async -> Bool
    func calendars() -> [CalendarInfo]
    /// Occurrences qui recoupent l'intervalle, récurrences déjà développées.
    func events(in interval: DateInterval) -> [StoredEvent]
    /// Calendrier « Totem » modifiable, créé au besoin.
    func totemCalendar(create: Bool) throws -> CalendarInfo?
    /// Événement « toute la journée » couvrant `days` (fin exclusive à minuit).
    func addAllDayEvent(title: String, days: DateInterval, calendarId: String) throws
    func removeEvent(identifier: String) throws
    /// Signale chaque modification du magasin (`EKEventStoreChanged`).
    func changes() -> AsyncStream<Void>
}

/// Magasin en mémoire, au comportement calqué sur EventKit (journée entière finie à 23:59:59).
@MainActor
final class InMemoryEventStore: EventStoreClient {
    var authorization: CalendarAuthorization
    var grantsAccess = true
    private(set) var storedCalendars: [CalendarInfo]
    private(set) var storedEvents: [StoredEvent]
    private var continuations: [UUID: AsyncStream<Void>.Continuation] = [:]

    init(calendars: [CalendarInfo] = [], events: [StoredEvent] = [], authorization: CalendarAuthorization = .fullAccess) {
        storedCalendars = calendars
        storedEvents = events
        self.authorization = authorization
    }

    func requestFullAccess() async -> Bool {
        if grantsAccess { authorization = .fullAccess }
        return grantsAccess
    }

    func calendars() -> [CalendarInfo] { storedCalendars }

    func events(in interval: DateInterval) -> [StoredEvent] {
        guard authorization == .fullAccess else { return [] }
        return storedEvents.filter { event in
            event.start < interval.end && (event.end > interval.start || (event.start == event.end && event.start >= interval.start))
        }
    }

    func totemCalendar(create: Bool) throws -> CalendarInfo? {
        if let existing = storedCalendars.first(where: { $0.title == DayStatusRules.totemCalendarTitle && $0.isWritable }) {
            return existing
        }
        guard create else { return nil }
        let calendar = CalendarInfo(id: "totem-\(storedCalendars.count + 1)", title: DayStatusRules.totemCalendarTitle,
                                    colorHex: "#30D158", isWritable: true)
        storedCalendars.append(calendar)
        notify()
        return calendar
    }

    func addAllDayEvent(title: String, days: DateInterval, calendarId: String) throws {
        let calendar = storedCalendars.first { $0.id == calendarId }
        storedEvents.append(StoredEvent(identifier: UUID().uuidString, title: title, start: days.start,
                                        end: days.end.addingTimeInterval(-1), isAllDay: true, location: nil,
                                        calendarId: calendarId, calendarTitle: calendar?.title, colorHex: calendar?.colorHex))
        notify()
    }

    func removeEvent(identifier: String) throws {
        storedEvents.removeAll { $0.identifier == identifier }
        notify()
    }

    func add(_ event: StoredEvent) {
        storedEvents.append(event)
        notify()
    }

    func changes() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.continuations[id] = nil }
        }
        return stream
    }

    private func notify() {
        for continuation in continuations.values { continuation.yield() }
    }
}
