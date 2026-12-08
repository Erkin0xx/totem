import Foundation

/// Données lues une fois à l'ouverture de la page Quotidien, pour les compteurs et les ponts.
struct WorkOverview: Equatable, Sendable {
    var leaveDays: [LeaveDay] = []
    /// Clé : minuit du jour.
    var holidays: [Date: String] = [:]
    /// RTT, CP et JTT déjà posés à la journée, à partir de demain.
    var daysOff: Set<Date> = []
    /// Événements de sa copine sur les 12 prochains mois ; nil sans calendrier choisi.
    var partnerEvents: [CalendarEvent]?
    var partnerName: String?
    var calendarReadable = true
    var loadedAt: Date
}

enum WorkOverviewRules {
    /// Fenêtre à lire dans l'agenda : les deux périodes de référence et les 12 prochains mois.
    static func window(now: Date, settings: WorkSettings, time: TimeContext) -> DateInterval {
        let periods = LeaveKind.allCases.map { LeaveRules.period(settings.allowance($0).period, containing: now, time: time) }
        let horizonEnd = time.startOfDay(now, offsetDays: 1 + BridgeRules.horizonDays)
        let start = periods.map(\.start).min() ?? time.startOfDay(now)
        let end = max(horizonEnd, periods.map(\.end).max() ?? horizonEnd)
        return DateInterval(start: start, end: end)
    }

    static func make(events: [CalendarEvent], holidays: [Holiday], window: DateInterval, hasPartnerCalendar: Bool,
                     partnerName: String?, calendarReadable: Bool, now: Date, time: TimeContext) -> WorkOverview {
        var holidayMap: [Date: String] = [:]
        for holiday in holidays { holidayMap[time.startOfDay(holiday.date)] = holiday.name }
        let holidaySet = Set(holidayMap.keys)
        let tomorrow = time.startOfDay(now, offsetDays: 1)

        var daysOff = Set<Date>()
        for event in events where event.isAllDay && !event.isPartner {
            guard let kind = DayStatusRules.kind(ofTitle: event.title), kind != .limoges else { continue }
            var day = time.startOfDay(max(event.start, tomorrow))
            while day < event.end {
                daysOff.insert(day)
                day = time.startOfDay(day, offsetDays: 1)
            }
        }

        return WorkOverview(
            leaveDays: LeaveRules.leaveDays(from: events, in: window, holidays: holidaySet, time: time),
            holidays: holidayMap,
            daysOff: daysOff,
            partnerEvents: hasPartnerCalendar ? events.filter { $0.isPartner && $0.end > tomorrow } : nil,
            partnerName: partnerName,
            calendarReadable: calendarReadable,
            loadedAt: now
        )
    }

    /// Droits utilisés : ceux des Réglages, ou ceux de la démo quand l'agenda est en démo et rien n'est saisi.
    static func allowance(_ kind: LeaveKind, settings: WorkSettings, isDemo: Bool) -> LeaveAllowance? {
        let allowance = settings.allowance(kind)
        if allowance.isConfigured { return allowance }
        return isDemo ? LeaveRules.demoAllowance(kind) : nil
    }

    static func balance(_ kind: LeaveKind, overview: WorkOverview, settings: WorkSettings, isDemo: Bool, now: Date,
                        time: TimeContext) -> LeaveBalance? {
        guard let allowance = allowance(kind, settings: settings, isDemo: isDemo) else { return nil }
        return LeaveRules.balance(kind, allowance: allowance, days: overview.leaveDays, now: now, time: time)
    }

    /// Ponts des 12 prochains mois, dans la limite des RTT encore à poser si le compteur est réglé.
    static func bridges(overview: WorkOverview, rtt: LeaveBalance?, now: Date, time: TimeContext) -> [Bridge] {
        let input = BridgeInput(
            start: time.startOfDay(now, offsetDays: 1),
            holidays: overview.holidays,
            daysOff: overview.daysOff,
            partnerEvents: overview.partnerEvents,
            budget: rtt.map { Int(max(0, $0.freeToPlan).rounded(.down)) }
        )
        return BridgeRules.bridges(input, time: time)
    }
}
