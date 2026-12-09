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
    /// Rendez-vous sur trois lignes : heure, puis titre sur deux lignes.
    static let twoLineHeight: CGFloat = 62
    /// Rendez-vous sur deux lignes : heure, puis titre sur une ligne, quand la bande est basse.
    static let oneLineHeight: CGFloat = 42
    static let lineSpacing: CGFloat = 6

    /// Mise en page des rendez-vous d'une colonne.
    struct EventLines: Equatable, Sendable {
        /// Titre sur deux lignes (sinon une).
        var twoLineTitles: Bool
        /// Rendez-vous affichés.
        var shown: Int
        /// Rendez-vous comptés dans la dernière ligne, « N de plus » ; 0 : pas de ligne.
        var more: Int

        var lineHeight: CGFloat { twoLineTitles ? AgendaWeekRules.twoLineHeight : AgendaWeekRules.oneLineHeight }
    }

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

    /// Heure montrée devant un rendez-vous dans la colonne de `day` : un rendez-vous de plusieurs jours garde son
    /// heure de début le premier jour, puis « jusqu'à » son heure de fin le dernier, et « Journée » entre les deux.
    enum EventTime: Equatable, Sendable {
        case allDay
        case start(Date)
        case until(Date)
    }

    static func eventTime(_ event: CalendarEvent, on day: Date, time: TimeContext) -> EventTime {
        if event.isAllDay { return .allDay }
        let interval = time.dayInterval(containing: day)
        if event.start >= interval.start { return .start(event.start) }
        return event.end <= interval.end ? .until(event.end) : .allDay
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

    /// Lignes entières de `lineHeight` qui tiennent dans `height`, autant que la hauteur le permet.
    static func lineCapacity(height: CGFloat, lineHeight: CGFloat, spacing: CGFloat) -> Int {
        guard height.isFinite else { return .max }
        guard height >= lineHeight else { return 0 }
        return Int((height + spacing + 0.5) / (lineHeight + spacing))
    }

    /// Titres sur deux lignes tant que la bande montre au moins deux rendez-vous ainsi ; sur une ligne quand elle
    /// est basse, ou quand des rendez-vous ne tiennent pas et qu'une ligne par titre en montre davantage. Autant de
    /// rendez-vous que la hauteur en laisse ; s'ils ne tiennent pas tous, la ligne « N de plus » (une ligne courte)
    /// prend la dernière place, après autant de rendez-vous qu'il en tient au-dessus : jamais de « N de plus »
    /// au-dessus d'une place où un rendez-vous tiendrait.
    static func eventLines(count: Int, height: CGFloat) -> EventLines {
        let twoLines = fit(count: count, height: height, lineHeight: twoLineHeight)
        let oneLine = fit(count: count, height: height, lineHeight: oneLineHeight)
        let isTwoLine = lineCapacity(height: height, lineHeight: twoLineHeight, spacing: lineSpacing) >= 2
            && twoLines.shown >= oneLine.shown
        let chosen = isTwoLine ? twoLines : oneLine
        return EventLines(twoLineTitles: isTwoLine, shown: chosen.shown, more: chosen.more)
    }

    private static func fit(count: Int, height: CGFloat, lineHeight: CGFloat) -> (shown: Int, more: Int) {
        guard count > lineCapacity(height: height, lineHeight: lineHeight, spacing: lineSpacing) else { return (count, 0) }
        let above = lineCapacity(height: height - oneLineHeight - lineSpacing, lineHeight: lineHeight,
                                 spacing: lineSpacing)
        let shown = min(count - 1, above)
        return (shown, count - shown)
    }
}
