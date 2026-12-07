import Foundation

/// Nature d'un jour pour la lumière du matin.
enum DayVerdict: Hashable, Sendable, Codable {
    case office
    case weekend
    case holiday
    case status(DayStatusKind)
    /// Sans accès à l'agenda, un RTT ou un CP ne se voit pas : le jour n'est pas considéré comme travaillé.
    case calendarUnavailable

    var isOffice: Bool { self == .office }

    var label: String {
        switch self {
        case .office: "Jour au bureau"
        case .weekend: "Week-end"
        case .holiday: "Jour férié"
        case .status(let kind): kind.title
        case .calendarUnavailable: "Agenda non relié"
        }
    }
}

/// Jour au bureau : du lundi au vendredi, ni férié, ni RTT, CP, JTT ou Limoges.
enum WorkdayRule {
    static func verdict(for day: Date, isHoliday: Bool, statuses: [DayStatus], calendarReadable: Bool,
                        time: TimeContext) -> DayVerdict {
        if time.weekday(of: day).isWeekend { return .weekend }
        if isHoliday { return .holiday }
        guard calendarReadable else { return .calendarUnavailable }
        if let status = DayStatusRules.status(on: day, in: statuses, time: time) { return .status(status.kind) }
        return .office
    }
}

/// Verdicts des jours à venir, calculés hors de la boucle à la minute (les jours fériés peuvent attendre le réseau).
struct DayOutlook: Hashable, Sendable {
    /// Clé : minuit du jour à Paris.
    var verdicts: [Date: DayVerdict]
    var computedAt: Date

    static let horizonDays = 8

    func verdict(for day: Date, time: TimeContext) -> DayVerdict? {
        verdicts[time.startOfDay(day)]
    }
}
