import Foundation

/// Statuts du jour (RTT, CP, JTT, Limoges), lus dans les événements « toute la journée » au titre exact.
enum DayStatusRules {
    static let totemCalendarTitle = "Totem"

    /// Titre exact, sans tenir compte de la casse ni des espaces autour : « rtt » vaut « RTT ».
    static func kind(ofTitle title: String?) -> DayStatusKind? {
        guard let key = title?.matchKey, !key.isEmpty else { return nil }
        return DayStatusKind.allCases.first { $0.rawValue.matchKey == key }
    }

    /// Statuts trouvés dans tous les calendriers sauf celui de sa copine. Seuls les événements « toute la journée »
    /// comptent : une réunion intitulée « CP » ne fait pas un jour de congé.
    static func statuses(from raw: [StoredEvent], in interval: DateInterval, totemCalendarId: String?,
                         partnerCalendarId: String?, time: TimeContext) -> [DayStatus] {
        var seen = Set<String>()
        return raw.compactMap { event -> DayStatus? in
            guard !event.isCanceled, event.isAllDay, event.calendarId != partnerCalendarId,
                  let kind = kind(ofTitle: event.title) else { return nil }
            let days = AgendaRules.allDayBounds(start: event.start, end: event.end, time: time)
            guard days.start < interval.end, days.end > interval.start else { return nil }
            let id = AgendaRules.occurrenceId(event)
            guard seen.insert(id).inserted else { return nil }
            return DayStatus(id: id, kind: kind, interval: days,
                             isOwnedByTotem: totemCalendarId != nil && event.calendarId == totemCalendarId)
        }
        .sorted { ($0.interval.start, $0.kind.rawValue) < ($1.interval.start, $1.kind.rawValue) }
    }

    /// Statut d'un jour donné, pour les automatisations (lumière du matin).
    static func status(on day: Date, in statuses: [DayStatus], time: TimeContext) -> DayStatus? {
        let noon = time.date(on: day, at: WallClock(hour: 12, minute: 0))
        return statuses.first { $0.interval.start <= noon && noon < $0.interval.end }
    }

    /// Jours complets de `first` à `last` inclus, fin exclusive à minuit.
    static func days(from first: Date, through last: Date, time: TimeContext) -> DateInterval {
        let start = time.startOfDay(min(first, last))
        let end = time.startOfDay(max(first, last), offsetDays: 1)
        return DateInterval(start: start, end: end)
    }

    /// Ramène un intervalle quelconque à des journées entières, au moins une.
    static func wholeDays(_ interval: DateInterval, time: TimeContext) -> DateInterval {
        AgendaRules.allDayBounds(start: interval.start, end: interval.end, time: time)
    }

    /// Vrai si un statut du même type couvre déjà tous ces jours.
    static func isCovered(_ days: DateInterval, kind: DayStatusKind, by statuses: [DayStatus]) -> Bool {
        statuses.contains { $0.kind == kind && $0.interval.start <= days.start && $0.interval.end >= days.end }
    }

    /// « Vendredi 11 décembre » ou « Du lundi 14 décembre au mercredi 16 décembre ».
    static func daysText(_ interval: DateInterval, format: FrenchFormat) -> String {
        let last = format.time.startOfDay(interval.end, offsetDays: -1)
        guard last > interval.start else { return format.longDate(interval.start) }
        func lower(_ text: String) -> String { text.prefix(1).lowercased() + text.dropFirst() }
        return "Du \(lower(format.longDate(interval.start))) au \(lower(format.longDate(last)))"
    }
}
