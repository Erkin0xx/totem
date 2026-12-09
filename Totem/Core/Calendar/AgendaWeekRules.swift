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

/// Bande des jours de l'accueil (format Semaine, décision 029, révision « Agenda 5 jours + Musique »). Pure :
/// horloge et fuseau injectés.
///
/// Cinq jours glissants à l'écran, aujourd'hui en premier, et la bande défile jusqu'à quatorze jours. Quatorze :
/// quel que soit le jour, la semaine suivante entière est à portée (un lundi, elle finit au treizième jour), et
/// c'est l'horizon où se posent RTT, congés et télétravail. Au-delà, les prévisions s'arrêtent (10 jours, `WeatherWindow.dayCount`) et la page
/// Agenda prend le relais.
enum AgendaWeekRules {
    /// Jours de la bande, aujourd'hui compris.
    static let dayCount = 14
    /// Jours visibles à la fois.
    static let visibleDayCount = 5
    /// Secondes sans toucher après lesquelles la bande revient sur aujourd'hui : le temps de lire les jours suivants.
    /// Plus court que le retour à l'accueil (5 min par défaut) : c'est un écran mural, la vue de repos commence
    /// aujourd'hui.
    static let returnToTodayDelay: TimeInterval = 60
    /// Rendez-vous dont le titre prend deux lignes : heure, puis titre. Sert au seuil des titres sur deux lignes.
    static let twoLineHeight: CGFloat = 62
    static let lineSpacing: CGFloat = 6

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

    /// Vrai si la bande, dont le premier jour visible est `leading`, doit revenir sur aujourd'hui : après
    /// `returnToTodayDelay` sans activité, ou tout de suite si `leading` est passé (changement de jour).
    /// L'activité est la plus récente de `lastActivity` (touchers de la fenêtre) et de `lastBandMove` (dernier
    /// déplacement de la bande) : les actions VoiceOver et le défilement à trois doigts ne passent pas par un toucher.
    static func returnsToToday(leading: Date?, today: Date, lastActivity: Date, lastBandMove: Date = .distantPast,
                               now: Date) -> Bool {
        guard let leading, leading != today else { return false }
        if leading < today { return true }
        return now.timeIntervalSince(max(lastActivity, lastBandMove)) >= returnToTodayDelay
    }

    /// Premier jour visible après avoir avancé (ou reculé, `pages` négatif) d'autant de pages de cinq jours, borné à
    /// la bande : de `today` au dernier jour où les cinq colonnes restent pleines. Pour VoiceOver.
    static func leadingDay(from leading: Date, pages: Int, today: Date, time: TimeContext) -> Date {
        let current = time.calendar.dateComponents([.day], from: today, to: leading).day ?? 0
        let last = dayCount - visibleDayCount
        let target = min(max(current + pages * visibleDayCount, 0), last)
        return time.startOfDay(today, offsetDays: target)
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

    /// Titres sur deux lignes tant que la colonne tient au moins deux rendez-vous ainsi ; sur une seule quand la
    /// bande est basse.
    static func titleLines(height: CGFloat) -> Int {
        lineCapacity(height: height, lineHeight: twoLineHeight, spacing: lineSpacing) >= 2 ? 2 : 1
    }

    /// Rendez-vous d'une colonne à leur hauteur réelle (un titre court prend une ligne, un long deux) : tous s'ils
    /// tiennent ; sinon autant qu'il en tient au-dessus de la ligne « N de plus », qui prend la dernière place.
    /// Jamais de « N de plus » au-dessus d'une place où le rendez-vous suivant tiendrait.
    static func fitEvents(heights: [CGFloat], moreHeight: CGFloat, available: CGFloat,
                          spacing: CGFloat = lineSpacing) -> (shown: Int, more: Int) {
        func stack(_ count: Int) -> CGFloat {
            heights.prefix(count).reduce(0, +) + spacing * CGFloat(max(0, count - 1))
        }
        guard available.isFinite, stack(heights.count) > available + 0.5 else { return (heights.count, 0) }
        let shown = (0..<heights.count).last { count in
            stack(count) + (count > 0 ? spacing : 0) + moreHeight <= available + 0.5
        } ?? 0
        return (shown, heights.count - shown)
    }
}
