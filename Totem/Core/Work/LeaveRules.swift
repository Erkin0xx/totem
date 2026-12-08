import Foundation

/// Un jour de statut décompté : 1 pour une journée, 0,5 pour une demi-journée de RTT ou de CP.
struct LeaveDay: Hashable, Sendable {
    /// Minuit du jour à Paris.
    var day: Date
    var kind: DayStatusKind
    var amount: Double
}

/// Compteur d'un statut sur l'année civile suivie.
struct StatusCounter: Hashable, Sendable {
    var kind: DayStatusKind
    var year: DateInterval
    /// Droits plus report (RTT, CP) ou quota (JTT, Limoges) ; nil sans réglage.
    var total: Double?
    /// Pris jusqu'à aujourd'hui inclus, hors agenda compris.
    var taken: Double
    /// Posés dans l'agenda après aujourd'hui, dans l'année.
    var upcoming: Double

    /// Restants : le total moins ce qui est déjà pris. Les jours posés à venir en font partie.
    var remaining: Double? { total.map { $0 - taken } }
    /// Ce qu'il reste à poser.
    var freeToPlan: Double? { remaining.map { $0 - upcoming } }
}

/// Compteurs des statuts du jour par année civile, à partir des événements de l'agenda.
///
/// - Suivi à partir du 1er janvier 2027, remis à zéro chaque 1er janvier : un statut posé avant n'est jamais compté.
/// - Seuls les jours ouvrés comptent (lundi au vendredi, hors fériés) : un CP posé sur une semaine entière
///   décompte 5 jours, pas 7.
/// - Journée : événement « toute la journée » au titre exact `RTT`, `CP`, `JTT` ou `Limoges`, sans tenir compte
///   de la casse.
/// - Demi-journée, RTT et CP seulement : événement titré `RTT matin`, `CP après-midi`, `1/2 RTT`, `demi CP`...,
///   « toute la journée » ou à heure fixe. Un événement à heure fixe sans marqueur (une réunion « CP ») ne compte pas.
/// - Deux demi-journées le même jour font une journée, jamais plus. Le calendrier de sa copine est ignoré.
enum LeaveRules {
    static let halfDayMarkers = [
        "matin", "apres-midi", "apres midi", "aprem", "am", "pm", "1/2", "½", "demi", "demi-journee",
        "demi journee", "1/2 journee",
    ]

    /// Premier jour suivi : 1er janvier 2027 à Paris.
    static func trackingStart(time: TimeContext) -> Date {
        time.startOfDay(time.calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12)) ?? .distantPast)
    }

    /// Statut et durée d'un titre d'événement ; nil si ce n'est pas un statut.
    static func parse(title: String?) -> (kind: DayStatusKind, isHalfDay: Bool)? {
        if let kind = DayStatusRules.kind(ofTitle: title) { return (kind, false) }
        guard let key = title?.matchKey, !key.isEmpty else { return nil }
        for kind in DayStatusKind.allCases where kind.isLeave {
            let code = kind.title.matchKey
            for marker in halfDayMarkers where key == "\(code) \(marker)" || key == "\(marker) \(code)" {
                return (kind, true)
            }
        }
        return nil
    }

    /// Année civile qui contient `date`.
    static func year(containing date: Date, time: TimeContext) -> DateInterval {
        let year = time.calendar.component(.year, from: date)
        func start(_ value: Int) -> Date {
            time.startOfDay(time.calendar.date(from: DateComponents(year: value, month: 1, day: 1, hour: 12)) ?? date)
        }
        return DateInterval(start: start(year), end: start(year + 1))
    }

    /// Année affichée par les compteurs : l'année en cours, ou 2027 tant que le suivi n'a pas commencé.
    static func trackedYear(now: Date, time: TimeContext) -> DateInterval {
        year(containing: max(now, trackingStart(time: time)), time: time)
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

    /// Jours de statut trouvés dans les événements, jours ouvrés et suivis seulement, plafonnés à 1 par jour et
    /// par statut.
    static func leaveDays(from events: [CalendarEvent], in interval: DateInterval, holidays: Set<Date>,
                          time: TimeContext) -> [LeaveDay] {
        let start = max(interval.start, trackingStart(time: time))
        guard start < interval.end else { return [] }
        var amounts: [LeaveKey: Double] = [:]
        for event in events where !event.isPartner {
            guard let parsed = parse(title: event.title) else { continue }
            if event.isAllDay {
                var day = time.startOfDay(max(event.start, start))
                let end = min(event.end, interval.end)
                while day < end {
                    if isWorkingDay(day, holidays: holidays, time: time) {
                        amounts[LeaveKey(day: day, kind: parsed.kind), default: 0] += parsed.isHalfDay ? 0.5 : 1
                    }
                    day = time.startOfDay(day, offsetDays: 1)
                }
            } else if parsed.isHalfDay {
                let day = time.startOfDay(event.start)
                guard day >= start, day < interval.end,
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
        var kind: DayStatusKind
    }

    /// Compteur d'un statut sur une année. Aujourd'hui compte comme pris ; les jours après aujourd'hui sont
    /// « à venir ». `takenOutsideAgenda` ne vaut que pour RTT et CP.
    static func counter(_ kind: DayStatusKind, year: DateInterval, total: Double?, takenOutsideAgenda: Double = 0,
                        days: [LeaveDay], now: Date, time: TimeContext) -> StatusCounter {
        let tomorrow = time.startOfDay(now, offsetDays: 1)
        var taken = takenOutsideAgenda
        var upcoming = 0.0
        for day in days where day.kind == kind && day.day >= year.start && day.day < year.end {
            if day.day < tomorrow {
                taken += day.amount
            } else {
                upcoming += day.amount
            }
        }
        return StatusCounter(kind: kind, year: year, total: total, taken: taken, upcoming: upcoming)
    }

    /// Démo : des droits plausibles quand rien n'est saisi.
    static func demoAllowance(_ kind: DayStatusKind) -> LeaveAllowance? {
        switch kind {
        case .rtt: LeaveAllowance(entitlement: 20)
        case .cp: LeaveAllowance(entitlement: 25, carryOver: 3)
        case .jtt, .limoges: nil
        }
    }

    // MARK: Textes

    /// « 14 », « 14,5 ».
    static func amountText(_ value: Double) -> String {
        let rounded = (value * 2).rounded() / 2
        if rounded == rounded.rounded() { return "\(Int(rounded))" }
        return FrenchFormat.paris.decimal(rounded)
    }

    /// « RTT : 14 sur 20 restants », « JTT : 12 pris sur 40 ».
    static func summary(_ counter: StatusCounter) -> String {
        let parts = valueParts(counter)
        return "\(counter.kind.title) : \(parts.value) \(parts.rest)"
    }

    /// Le nombre en grand, le reste à côté : (« 14 », « sur 20 restants »), (« 12 », « pris sur 40 »), (« 3 », « pris »).
    static func valueParts(_ counter: StatusCounter) -> (value: String, rest: String) {
        guard let total = counter.total else { return (amountText(counter.taken), "pris") }
        guard counter.kind.isLeave, let remaining = counter.remaining else {
            return (amountText(counter.taken), "pris sur \(amountText(total))")
        }
        if remaining < 0 {
            return (amountText(-remaining), "de dépassement sur \(amountText(total))")
        }
        return (amountText(remaining), "sur \(amountText(total)) \(plural(remaining, "restant", "restants"))")
    }

    /// « dont 3 posés à venir » pour un congé avec droits, « 3 à venir » sinon ; « Aucun à venir » à défaut.
    static func upcomingText(_ counter: StatusCounter) -> String {
        guard counter.upcoming > 0 else {
            return counter.kind.isLeave && counter.total != nil ? "Aucun posé à venir" : "Aucun à venir"
        }
        let amount = amountText(counter.upcoming)
        if counter.kind.isLeave, counter.total != nil {
            return "dont \(amount) \(plural(counter.upcoming, "posé", "posés")) à venir"
        }
        return "\(amount) à venir"
    }

    /// « Année 2027 ».
    static func yearText(_ year: DateInterval, time: TimeContext) -> String {
        "Année \(time.calendar.component(.year, from: year.start))"
    }

    /// Le français met le singulier en dessous de 2.
    static func plural(_ value: Double, _ singular: String, _ pluralForm: String) -> String {
        abs(value) < 2 ? singular : pluralForm
    }
}
