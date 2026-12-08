import Foundation

/// Données lues une fois à l'ouverture de la page Quotidien, pour les compteurs et les ponts.
struct WorkOverview: Equatable, Sendable {
    var leaveDays: [LeaveDay] = []
    /// Clé : minuit du jour.
    var holidays: [Date: String] = [:]
    /// RTT et CP déjà posés à la journée, à partir de demain. JTT (télétravail) et Limoges sont travaillés.
    var daysOff: Set<Date> = []
    /// Événements de sa copine sur les 12 prochains mois ; nil sans calendrier choisi.
    var partnerEvents: [CalendarEvent]?
    var partnerName: String?
    var calendarReadable = true
    var loadedAt: Date
}

enum WorkOverviewRules {
    /// Fenêtre à lire dans l'agenda : l'année suivie et les 12 prochains mois.
    static func window(now: Date, time: TimeContext) -> DateInterval {
        let year = LeaveRules.trackedYear(now: now, time: time)
        let horizonEnd = time.startOfDay(now, offsetDays: 1 + BridgeRules.horizonDays)
        return DateInterval(start: min(year.start, time.startOfDay(now)), end: max(horizonEnd, year.end))
    }

    static func make(events: [CalendarEvent], holidays: [Holiday], window: DateInterval, hasPartnerCalendar: Bool,
                     partnerName: String?, calendarReadable: Bool, now: Date, time: TimeContext) -> WorkOverview {
        var holidayMap: [Date: String] = [:]
        for holiday in holidays { holidayMap[time.startOfDay(holiday.date)] = holiday.name }
        let holidaySet = Set(holidayMap.keys)
        let tomorrow = time.startOfDay(now, offsetDays: 1)

        var daysOff = Set<Date>()
        for event in events where event.isAllDay && !event.isPartner {
            guard let kind = DayStatusRules.kind(ofTitle: event.title), kind.isLeave else { continue }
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

    /// Droits d'un congé : ceux des Réglages, ou ceux de la démo quand l'agenda est en démo et rien n'est saisi.
    static func allowance(_ kind: DayStatusKind, settings: WorkSettings, isDemo: Bool) -> LeaveAllowance? {
        guard let allowance = settings.allowance(kind) else { return nil }
        if allowance.isConfigured { return allowance }
        return isDemo ? LeaveRules.demoAllowance(kind) : nil
    }

    /// Compteur d'un statut sur l'année suivie : droits et report pour RTT et CP, quota facultatif sinon.
    static func counter(_ kind: DayStatusKind, overview: WorkOverview, settings: WorkSettings, isDemo: Bool, now: Date,
                        time: TimeContext) -> StatusCounter {
        let year = LeaveRules.trackedYear(now: now, time: time)
        if kind.isLeave {
            let allowance = allowance(kind, settings: settings, isDemo: isDemo)
            return LeaveRules.counter(kind, year: year, total: allowance?.total,
                                      takenOutsideAgenda: allowance?.takenOutsideAgenda ?? 0,
                                      days: overview.leaveDays, now: now, time: time)
        }
        return LeaveRules.counter(kind, year: year, total: settings.quota(kind), days: overview.leaveDays, now: now,
                                  time: time)
    }

    /// Ponts des 12 prochains mois.
    static func bridges(overview: WorkOverview, settings: WorkSettings, isDemo: Bool, now: Date,
                        time: TimeContext) -> [Bridge] {
        let input = BridgeInput(
            start: time.startOfDay(now, offsetDays: 1),
            holidays: overview.holidays,
            daysOff: overview.daysOff,
            partnerEvents: overview.partnerEvents,
            budgets: budgets(overview: overview, settings: settings, isDemo: isDemo, now: now, time: time)
        )
        return BridgeRules.bridges(input, time: time)
    }

    /// RTT disponibles par année. Année suivie : les RTT encore à poser. Année suivante : les droits saisis moins
    /// ce qui y est déjà posé (le report se saisit à la main chaque année). Avant le début du suivi, pas de limite.
    /// Compteur RTT non réglé : pas de limite.
    static func budgets(overview: WorkOverview, settings: WorkSettings, isDemo: Bool, now: Date,
                        time: TimeContext) -> [BridgeBudget] {
        guard let allowance = allowance(.rtt, settings: settings, isDemo: isDemo) else { return [] }
        let current = counter(.rtt, overview: overview, settings: settings, isDemo: isDemo, now: now, time: time)
        let next = LeaveRules.year(containing: current.year.end, time: time)
        let postedNext = overview.leaveDays
            .filter { $0.kind == .rtt && $0.day >= next.start && $0.day < next.end }
            .reduce(0) { $0 + $1.amount }
        func whole(_ value: Double) -> Int { Int(max(0, value).rounded(.down)) }
        return [
            BridgeBudget(period: current.year, days: whole(current.freeToPlan ?? 0)),
            BridgeBudget(period: next, days: whole(allowance.entitlement - postedNext)),
        ]
    }
}
