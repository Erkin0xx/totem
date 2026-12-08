import Foundation

/// Un jour de congé décompté : 1 pour une journée, 0,5 pour une demi-journée.
struct LeaveDay: Hashable, Sendable {
    /// Minuit du jour à Paris.
    var day: Date
    var kind: LeaveKind
    var amount: Double
}

/// Solde d'un compteur sur sa période de référence.
struct LeaveBalance: Hashable, Sendable {
    var kind: LeaveKind
    var period: DateInterval
    /// Droits plus report.
    var total: Double
    /// Pris jusqu'à aujourd'hui inclus, hors agenda compris.
    var taken: Double
    /// Posés dans l'agenda après aujourd'hui, sur la période.
    var upcoming: Double

    /// Restants : le total moins ce qui est déjà pris. Les jours posés à venir en font partie.
    var remaining: Double { total - taken }
    /// Ce qu'il reste à poser.
    var freeToPlan: Double { remaining - upcoming }
}

/// Décompte des RTT et des CP à partir des statuts posés dans l'agenda.
///
/// - Seuls les jours ouvrés comptent (lundi au vendredi, hors fériés) : un CP posé sur une semaine
///   entière dans l'agenda décompte 5 jours, pas 7.
/// - Journée : événement « toute la journée » au titre exact `RTT` ou `CP`.
/// - Demi-journée : événement « toute la journée » titré `RTT matin`, `CP après-midi`, `1/2 RTT`,
///   `demi CP`..., ou événement à heure fixe titré comme un congé. JTT et Limoges ne se décomptent pas.
/// - Deux demi-journées le même jour font une journée, jamais plus.
/// - Le calendrier de sa copine est ignoré.
enum LeaveRules {
    static let halfDayMarkers = [
        "matin", "apres-midi", "apres midi", "aprem", "am", "pm", "1/2", "½", "demi", "demi-journee",
        "demi journee", "1/2 journee",
    ]

    /// Type et durée d'un titre d'événement ; nil si ce n'est pas un congé décompté.
    static func parse(title: String?) -> (kind: LeaveKind, isHalfDay: Bool)? {
        guard let key = title?.matchKey, !key.isEmpty else { return nil }
        for kind in LeaveKind.allCases {
            let code = kind.title.matchKey
            if key == code { return (kind, false) }
            for marker in halfDayMarkers where key == "\(code) \(marker)" || key == "\(marker) \(code)" {
                return (kind, true)
            }
        }
        return nil
    }

    /// Période de référence qui contient `date`.
    static func period(_ kind: LeavePeriodKind, containing date: Date, time: TimeContext) -> DateInterval {
        let parts = time.calendar.dateComponents([.year, .month], from: date)
        let year = parts.year ?? 2026
        let firstYear = kind == .juneToMay && (parts.month ?? 1) < 6 ? year - 1 : year
        let startMonth = kind == .juneToMay ? 6 : 1
        let start = time.calendar.date(from: DateComponents(year: firstYear, month: startMonth, day: 1)) ?? date
        let end = time.calendar.date(from: DateComponents(year: firstYear + 1, month: startMonth, day: 1)) ?? date
        return DateInterval(start: time.startOfDay(start), end: time.startOfDay(end))
    }

    /// Années civiles touchées par un intervalle, pour demander les jours fériés.
    static func years(of interval: DateInterval, time: TimeContext) -> [Int] {
        let first = time.calendar.component(.year, from: interval.start)
        let last = time.calendar.component(.year, from: interval.end.addingTimeInterval(-1))
        return Array(first...max(first, last))
    }

    static func isWorkingDay(_ day: Date, holidays: Set<Date>, time: TimeContext) -> Bool {
        !time.weekday(of: day).isWeekend && !holidays.contains(time.startOfDay(day))
    }

    /// Jours de congé trouvés dans les événements, jours ouvrés seulement, plafonnés à 1 par jour et par type.
    static func leaveDays(from events: [CalendarEvent], in interval: DateInterval, holidays: Set<Date>,
                          time: TimeContext) -> [LeaveDay] {
        var amounts: [LeaveKey: Double] = [:]
        for event in events where !event.isPartner {
            guard let parsed = parse(title: event.title) else { continue }
            if event.isAllDay {
                var day = time.startOfDay(max(event.start, interval.start))
                let end = min(event.end, interval.end)
                while day < end {
                    if isWorkingDay(day, holidays: holidays, time: time) {
                        amounts[LeaveKey(day: day, kind: parsed.kind), default: 0] += parsed.isHalfDay ? 0.5 : 1
                    }
                    day = time.startOfDay(day, offsetDays: 1)
                }
            } else {
                let day = time.startOfDay(event.start)
                guard day >= interval.start, day < interval.end,
                      isWorkingDay(day, holidays: holidays, time: time) else { continue }
                amounts[LeaveKey(day: day, kind: parsed.kind), default: 0] += 0.5
            }
        }
        return amounts
            .map { LeaveDay(day: $0.key.day, kind: $0.key.kind, amount: min(1, $0.value)) }
            .sorted { ($0.day, $0.kind.rawValue) < ($1.day, $1.kind.rawValue) }
    }

    private struct LeaveKey: Hashable {
        var day: Date
        var kind: LeaveKind
    }

    /// Solde d'un compteur. Aujourd'hui compte comme pris ; les jours après aujourd'hui sont « à venir ».
    static func balance(_ kind: LeaveKind, allowance: LeaveAllowance, days: [LeaveDay], now: Date,
                        time: TimeContext) -> LeaveBalance {
        let period = period(allowance.period, containing: now, time: time)
        let tomorrow = time.startOfDay(now, offsetDays: 1)
        var taken = allowance.takenOutsideAgenda
        var upcoming = 0.0
        for day in days where day.kind == kind && day.day >= period.start && day.day < period.end {
            if day.day < tomorrow {
                taken += day.amount
            } else {
                upcoming += day.amount
            }
        }
        return LeaveBalance(kind: kind, period: period, total: allowance.total, taken: taken, upcoming: upcoming)
    }

    /// Démo : des droits plausibles quand rien n'est saisi.
    static func demoAllowance(_ kind: LeaveKind) -> LeaveAllowance {
        switch kind {
        case .rtt: LeaveAllowance(entitlement: 20, carryOver: 0, takenOutsideAgenda: 5, period: .calendarYear)
        case .cp: LeaveAllowance(entitlement: 25, carryOver: 2, takenOutsideAgenda: 9, period: .juneToMay)
        }
    }

    // MARK: Textes

    /// « 14 », « 14,5 ».
    static func amountText(_ value: Double) -> String {
        let rounded = (value * 2).rounded() / 2
        if rounded == rounded.rounded() { return "\(Int(rounded))" }
        return FrenchFormat.paris.decimal(rounded)
    }

    /// « RTT : 14 sur 20 restants ».
    static func summary(_ balance: LeaveBalance) -> String {
        "\(balance.kind.title) : \(remainingText(balance))"
    }

    /// « 14 sur 20 restants », « 1 sur 20 restant », « 2 de dépassement ».
    static func remainingText(_ balance: LeaveBalance) -> String {
        let parts = remainingParts(balance)
        return "\(parts.value) \(parts.rest)"
    }

    /// Le nombre en grand, le reste à côté : (« 14 », « sur 20 restants »).
    static func remainingParts(_ balance: LeaveBalance) -> (value: String, rest: String) {
        let remaining = balance.remaining
        if remaining < 0 {
            return (amountText(-remaining), "de dépassement sur \(amountText(balance.total))")
        }
        return (amountText(remaining), "sur \(amountText(balance.total)) \(plural(remaining, "restant", "restants"))")
    }

    /// « dont 3 posés à venir », nil s'il n'y en a pas.
    static func upcomingText(_ balance: LeaveBalance) -> String? {
        guard balance.upcoming > 0 else { return nil }
        return "dont \(amountText(balance.upcoming)) \(plural(balance.upcoming, "posé", "posés")) à venir"
    }

    /// « Année 2026 », « Juin 2026 à mai 2027 ».
    static func periodText(_ balance: LeaveBalance, time: TimeContext) -> String {
        let startYear = time.calendar.component(.year, from: balance.period.start)
        let endYear = time.calendar.component(.year, from: balance.period.end.addingTimeInterval(-1))
        return startYear == endYear ? "Année \(startYear)" : "Juin \(startYear) à mai \(endYear)"
    }

    /// Le français met le singulier en dessous de 2.
    static func plural(_ value: Double, _ singular: String, _ pluralForm: String) -> String {
        abs(value) < 2 ? singular : pluralForm
    }
}
