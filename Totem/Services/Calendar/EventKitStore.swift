import EventKit
import UIKit

/// EventKit, accès complet (iOS 17). Tout passe par le main actor : les fenêtres lues sont courtes.
@MainActor
final class EventKitStore: EventStoreClient {
    private var store = EKEventStore()

    var authorization: CalendarAuthorization {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .denied: .denied
        case .writeOnly: .writeOnly
        case .fullAccess: .fullAccess
        // `.authorized` (déprécié) partage la valeur de `.fullAccess`. Un statut inconnu d'un futur iPadOS
        // ne doit pas faire lire ni écrire l'agenda sans accord explicite.
        @unknown default: .denied
        }
    }

    func requestFullAccess() async -> Bool {
        let granted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            store.requestFullAccessToEvents { granted, error in
                if let error {
                    Log.calendar.error("Accès à l'agenda refusé : \(error.localizedDescription, privacy: .public)")
                }
                continuation.resume(returning: granted)
            }
        }
        // Un magasin créé avant l'autorisation ne voit pas les calendriers : on repart d'un neuf.
        if granted { store = EKEventStore() }
        return granted
    }

    func calendars() -> [CalendarInfo] {
        store.calendars(for: .event)
            .map(info)
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func events(in interval: DateInterval) -> [StoredEvent] {
        guard authorization == .fullAccess else { return [] }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return store.events(matching: predicate).map { event in
            StoredEvent(
                identifier: event.eventIdentifier ?? event.calendarItemIdentifier,
                title: event.title,
                start: event.startDate,
                end: event.endDate ?? event.startDate,
                isAllDay: event.isAllDay,
                location: event.location,
                calendarId: event.calendar?.calendarIdentifier ?? "",
                calendarTitle: event.calendar?.title,
                colorHex: event.calendar.flatMap { Self.hex($0.cgColor) },
                isCanceled: event.status == .canceled
            )
        }
    }

    func totemCalendar(create: Bool) throws -> CalendarInfo? {
        let candidates = store.calendars(for: .event).filter {
            $0.title == DayStatusRules.totemCalendarTitle && $0.allowsContentModifications
        }
        if let existing = candidates.first(where: { Self.isICloud($0.source) }) ?? candidates.first {
            return info(existing)
        }
        guard create else { return nil }
        guard let source = preferredSource() else {
            throw CalendarError.saveFailed("aucun compte de calendrier disponible")
        }
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = DayStatusRules.totemCalendarTitle
        calendar.source = source
        calendar.cgColor = UIColor(red: 0.19, green: 0.82, blue: 0.35, alpha: 1).cgColor
        try store.saveCalendar(calendar, commit: true)
        Log.calendar.info("Calendrier Totem créé sur la source \(source.title, privacy: .public)")
        return info(calendar)
    }

    func addAllDayEvent(title: String, days: DateInterval, calendarId: String) throws {
        guard let calendar = store.calendar(withIdentifier: calendarId) else {
            throw CalendarError.saveFailed("calendrier Totem introuvable")
        }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = title
        event.isAllDay = true
        event.startDate = days.start
        // EventKit tient la fin d'une journée entière pour inclusive : 23:59:59 du dernier jour,
        // sinon le jour suivant serait couvert lui aussi.
        event.endDate = days.end.addingTimeInterval(-1)
        try store.save(event, span: .thisEvent, commit: true)
    }

    func removeEvent(identifier: String) throws {
        guard let event = store.event(withIdentifier: identifier) else { return }
        try store.remove(event, span: .thisEvent, commit: true)
    }

    func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let token = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { _ in
            continuation.yield()
        }
        let observer = ObserverToken(value: token)
        continuation.onTermination = { _ in NotificationCenter.default.removeObserver(observer.value) }
        return stream
    }

    // MARK: Aides

    private func preferredSource() -> EKSource? {
        store.sources.first(where: Self.isICloud)
            ?? store.defaultCalendarForNewEvents?.source
            ?? store.sources.first { $0.sourceType == .local }
    }

    private static func isICloud(_ source: EKSource?) -> Bool {
        guard let source else { return false }
        return source.sourceType == .calDAV && source.title.localizedCaseInsensitiveContains("icloud")
    }

    private func info(_ calendar: EKCalendar) -> CalendarInfo {
        CalendarInfo(id: calendar.calendarIdentifier, title: calendar.title,
                     colorHex: Self.hex(calendar.cgColor), isWritable: calendar.allowsContentModifications)
    }

    private static func hex(_ color: CGColor?) -> String? {
        guard let color,
              let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = color.converted(to: srgb, intent: .defaultIntent, options: nil),
              let components = converted.components, components.count >= 3 else { return nil }
        return RGBColor(red: components[0], green: components[1], blue: components[2]).hex
    }
}

/// Jeton d'observateur `NotificationCenter`, retiré à la fin du flux.
/// `@unchecked Sendable` : le jeton renvoyé par `addObserver` n'est pas déclaré Sendable, mais il n'est jamais
/// modifié ; il ne sert qu'à `removeObserver`, que NotificationCenter accepte depuis n'importe quel fil.
struct ObserverToken: @unchecked Sendable {
    let value: any NSObjectProtocol
}
