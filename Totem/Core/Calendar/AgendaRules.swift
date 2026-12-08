import Foundation

/// Règles de l'agenda, indépendantes d'EventKit : normalisation, fenêtre, tri, regroupement.
enum AgendaRules {
    static let untitled = "Sans titre"
    /// L'accueil montre la journée et le lendemain jusqu'à midi.
    static let tomorrowMorningEnd = WallClock(hour: 12, minute: 0)
    private static let french = Locale(identifier: "fr_FR")

    /// Identifiant stable d'une occurrence : celui d'EventKit est commun à toute la récurrence.
    static func occurrenceId(_ event: StoredEvent) -> String {
        "\(event.identifier)@\(Int(event.start.timeIntervalSince1970))"
    }

    /// Journée entière : début à minuit à Paris, fin exclusive à minuit. Une fin EventKit à 23:59:59 passe au
    /// minuit suivant ; une fin absente, égale ou antérieure au début donne une journée.
    static func allDayBounds(start: Date, end: Date, time: TimeContext) -> DateInterval {
        let first = time.startOfDay(start)
        var last = end == time.startOfDay(end) ? end : time.startOfDay(end, offsetDays: 1)
        if last <= first { last = time.startOfDay(first, offsetDays: 1) }
        return DateInterval(start: first, end: last)
    }

    static func normalize(_ raw: StoredEvent, time: TimeContext, settings: CalendarSettings) -> CalendarEvent {
        var start = raw.start
        var end = max(raw.end, raw.start)
        if raw.isAllDay {
            let bounds = allDayBounds(start: raw.start, end: raw.end, time: time)
            start = bounds.start
            end = bounds.end
        }
        let isPartner = settings.partnerCalendarId != nil && raw.calendarId == settings.partnerCalendarId
        return CalendarEvent(
            id: occurrenceId(raw),
            title: raw.title?.nonEmptyTrimmed ?? untitled,
            start: start,
            end: end,
            isAllDay: raw.isAllDay,
            location: raw.location?.nonEmptyTrimmed,
            calendarId: raw.calendarId,
            calendarTitle: raw.calendarTitle,
            colorHex: isPartner ? settings.partnerColorHex : raw.colorHex,
            isPartner: isPartner
        )
    }

    /// Retenu s'il recoupe la fenêtre (en cours inclus) ; un événement de durée nulle s'il commence dans la fenêtre.
    static func overlaps(_ event: CalendarEvent, _ interval: DateInterval) -> Bool {
        guard event.start < interval.end else { return false }
        if event.start == event.end { return event.start >= interval.start }
        return event.end > interval.start
    }

    /// Calendrier affiché sur l'accueil : tous si aucun n'est choisi ; celui de sa copine toujours.
    static func isVisible(calendarId: String, settings: CalendarSettings) -> Bool {
        settings.visibleCalendarIds.isEmpty
            || settings.visibleCalendarIds.contains(calendarId)
            || calendarId == settings.partnerCalendarId
    }

    /// Annulés exclus, fenêtre appliquée, tri par début puis titre.
    static func select(_ raw: [StoredEvent], in interval: DateInterval, time: TimeContext,
                       settings: CalendarSettings, onlyVisible: Bool = false) -> [CalendarEvent] {
        var seen = Set<String>()
        return raw
            .filter { !$0.isCanceled && (!onlyVisible || isVisible(calendarId: $0.calendarId, settings: settings)) }
            .map { normalize($0, time: time, settings: settings) }
            .filter { overlaps($0, interval) && seen.insert($0.id).inserted }
            .sorted(by: precedes)
    }

    static func precedes(_ a: CalendarEvent, _ b: CalendarEvent) -> Bool {
        if a.start != b.start { return a.start < b.start }
        return a.title.compare(b.title, options: [.caseInsensitive], range: nil, locale: french) == .orderedAscending
    }

    /// De maintenant au lendemain midi, à Paris.
    static func homeInterval(now: Date, time: TimeContext) -> DateInterval {
        let end = time.date(on: time.startOfDay(now, offsetDays: 1), at: tomorrowMorningEnd)
        return DateInterval(start: now, end: max(end, now))
    }

    /// Partage en « aujourd'hui » (dont ce qui a commencé avant) et « demain matin ».
    static func split(_ events: [CalendarEvent], now: Date, time: TimeContext) -> (today: [CalendarEvent], tomorrow: [CalendarEvent]) {
        let tomorrow = time.startOfDay(now, offsetDays: 1)
        let upcoming = events.filter { $0.end > now || ($0.start == $0.end && $0.start >= now) }
        return (upcoming.filter { $0.start < tomorrow }, upcoming.filter { $0.start >= tomorrow })
    }

    /// Ordre d'un groupe sur l'accueil : ce qui se passe en ce moment, puis les journées entières (sur une ligne
    /// compacte), puis le reste dans l'ordre chronologique. Une journée entière ne cache jamais l'événement en cours.
    static func homeOrder(_ events: [CalendarEvent], now: Date) -> [CalendarEvent] {
        let ongoing = events.filter { !$0.isAllDay && $0.start <= now && now < $0.end }
        let allDay = events.filter(\.isAllDay)
        let rest = events.filter { !$0.isAllDay && !($0.start <= now && now < $0.end) }
        return ongoing + allDay + rest
    }
}
