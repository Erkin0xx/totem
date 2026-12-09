import Foundation

/// Ce que dit un jour de l'agenda, en un mot : statut posé, férié ou pont.
enum AgendaDayTag: Hashable, Sendable {
    case status(DayStatusKind)
    case holiday(String)
    /// Jour de semaine coincé entre un férié et le week-end (ou un autre férié).
    case bridge

    /// « Télétravail », « RTT », « Congé », « Limoges », « Férié », « Pont » : les mots d'Erki, pas les codes.
    var label: String {
        switch self {
        case .status(let kind): AgendaDayTag.label(kind)
        case .holiday: "Férié"
        case .bridge: "Pont"
        }
    }

    static func label(_ kind: DayStatusKind) -> String {
        switch kind {
        case .jtt: "Télétravail"
        case .rtt: "RTT"
        case .cp: "Congé"
        case .limoges: "Limoges"
        }
    }

    var spoken: String {
        switch self {
        case .status(let kind): kind == .rtt ? "RTT" : label
        case .holiday(let name): "férié, \(name)"
        case .bridge: "pont"
        }
    }
}

/// Un jour de la bande de la semaine.
struct AgendaDay: Identifiable, Hashable, Sendable {
    /// Minuit du jour à Paris.
    var date: Date
    var weekday: Weekday
    var dayNumber: Int
    var isToday: Bool
    var tag: AgendaDayTag?
    /// Rendez-vous du jour, journées entières d'abord, sans les statuts (ils sont dans `tag`). Aujourd'hui, ceux qui
    /// sont finis n'y sont plus.
    var events: [CalendarEvent]
    var birthdays: [Birthday]
    /// Bacs ramassés ce jour-là.
    var bins: [BinRule]
    var forecast: DayForecast?

    var id: Date { date }
    var isWeekend: Bool { weekday.isWeekend }
}

/// Bande des sept jours de l'accueil (format Semaine, décision 029). Pure : horloge et fuseau injectés.
enum AgendaWeekRules {
    static let dayCount = 7
    /// Lignes de rendez-vous par jour, au plus ; au-delà, la dernière ligne devient « N de plus ».
    static let maxEventLines = 3

    static func days(now: Date, events: [CalendarEvent], statuses: [DayStatus], holidays: [Holiday],
                     birthdays: [Birthday], bins: BinSettings, forecasts: [DayForecast],
                     time: TimeContext) -> [AgendaDay] {
        let today = time.startOfDay(now)
        return (0..<dayCount).map { offset in
            let day = time.startOfDay(today, offsetDays: offset)
            let interval = time.dayInterval(containing: day)
            let dayEvents = events
                .filter { AgendaRules.overlaps($0, interval) }
                .filter { !($0.isAllDay && DayStatusRules.kind(ofTitle: $0.title) != nil) }
                .filter { offset > 0 || $0.end > now || ($0.start == $0.end && $0.start >= now) }
                .sorted { a, b in
                    if a.isAllDay != b.isAllDay { return a.isAllDay }
                    return AgendaRules.precedes(a, b)
                }
            let weekday = time.weekday(of: day)
            return AgendaDay(
                date: day, weekday: weekday, dayNumber: time.calendar.component(.day, from: day),
                isToday: offset == 0,
                tag: tag(on: day, statuses: statuses, holidays: holidays, time: time),
                events: dayEvents,
                birthdays: birthdays.filter { time.isSameDay($0.date, day) },
                bins: bins.rules.filter { $0.weekday == weekday },
                forecast: forecasts.first { time.isSameDay($0.date, day) }
            )
        }
    }

    /// Statut posé, sinon férié, sinon pont.
    static func tag(on day: Date, statuses: [DayStatus], holidays: [Holiday], time: TimeContext) -> AgendaDayTag? {
        if let status = DayStatusRules.status(on: day, in: statuses, time: time) { return .status(status.kind) }
        if let holiday = holidays.first(where: { time.isSameDay($0.date, day) }) { return .holiday(holiday.name) }
        return isBridge(day, holidays: holidays, time: time) ? .bridge : nil
    }

    /// Jour ouvré entre un férié et un jour chômé (week-end ou autre férié), d'un côté ou de l'autre : le jeudi de
    /// l'Ascension rend le vendredi « pont », un mardi férié rend le lundi « pont ».
    static func isBridge(_ day: Date, holidays: [Holiday], time: TimeContext) -> Bool {
        func isHoliday(_ date: Date) -> Bool { holidays.contains { time.isSameDay($0.date, date) } }
        func isOff(_ date: Date) -> Bool { time.weekday(of: date).isWeekend || isHoliday(date) }
        guard !isOff(day) else { return false }
        let before = time.startOfDay(day, offsetDays: -1)
        let after = time.startOfDay(day, offsetDays: 1)
        return (isHoliday(before) && isOff(after)) || (isHoliday(after) && isOff(before))
    }

    /// Lignes de rendez-vous qui tiennent dans `height`, `maxEventLines` au plus.
    static func lineCapacity(height: CGFloat, lineHeight: CGFloat, spacing: CGFloat) -> Int {
        guard height.isFinite else { return maxEventLines }
        guard height >= lineHeight else { return 0 }
        return min(maxEventLines, Int((height + spacing) / (lineHeight + spacing)))
    }

    /// Rendez-vous affichés et restants : tous s'ils tiennent, sinon la dernière ligne dit « N de plus ».
    static func visibleEvents(count: Int, capacity: Int) -> (shown: Int, more: Int) {
        guard count > capacity else { return (count, 0) }
        let shown = max(0, capacity - 1)
        return (shown, count - shown)
    }
}
