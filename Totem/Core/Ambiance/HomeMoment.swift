import Foundation

/// Grandes plages de la journée vues par l'accueil.
enum DayPeriod: String, CaseIterable, Codable, Sendable, Identifiable {
    case morning, day, evening, night

    var id: String { rawValue }

    var label: String {
        switch self {
        case .morning: "Matin"
        case .day: "Journée"
        case .evening: "Soirée"
        case .night: "Nuit"
        }
    }
}

/// Moment de la maison qui décide de l'ordre et de la visibilité des cartes de l'accueil.
struct HomeMoment: Hashable, Sendable {
    var period: DayPeriod
    /// Week-end, férié, RTT, CP : pas de départ au bureau ce jour-là.
    var isDayOff: Bool
    /// Maison vide d'après la présence.
    var isAbsent: Bool

    /// Accueil de la V1, utilisé quand l'adaptation est désactivée.
    static let standard = HomeMoment(period: .day, isDayOff: false, isAbsent: false)

    var label: String {
        if isAbsent { return "Maison vide" }
        return "\(period.label), \(isDayOff ? "jour de repos" : "jour au bureau")"
    }
}

/// Bornes du moment. Le soir suit le coucher du soleil, borné pour rester une soirée plausible
/// (pas avant 16 h en hiver, pas après 19 h en été). La nuit commence plus tard la veille d'un jour de repos.
enum HomeMomentRules {
    static let morningStart = WallClock(hour: 5, minute: 0)
    static let officeMorningEnd = WallClock(hour: 10, minute: 0)
    static let dayOffMorningEnd = WallClock(hour: 11, minute: 30)
    static let earliestEvening = WallClock(hour: 16, minute: 0)
    static let latestEvening = WallClock(hour: 19, minute: 0)
    /// Sans heure de coucher connue.
    static let fallbackEvening = WallClock(hour: 18, minute: 0)
    /// Le soir commence ce nombre de minutes avant le coucher du soleil.
    static let eveningLeadMinutes = 45
    static let nightBeforeOfficeDay = WallClock(hour: 23, minute: 0)
    /// Veille d'un jour de repos : la soirée va jusqu'à minuit.
    static let nightBeforeDayOff = 24 * 60

    /// - Parameters:
    ///   - today: verdict du jour d'après les automatisations, nil s'il n'est pas encore calculé.
    ///   - tomorrow: verdict du lendemain, pour l'heure de la nuit.
    static func moment(at now: Date, sunset: Date?, today: DayVerdict?, tomorrow: DayVerdict?, presence: PresenceState,
                       isGoodNight: Bool, time: TimeContext) -> HomeMoment {
        let todayOff = isDayOff(now, verdict: today, time: time)
        let tomorrowOff = isDayOff(time.startOfDay(now, offsetDays: 1), verdict: tomorrow, time: time)
        let period = isGoodNight ? .night : period(at: now, sunset: sunset, isDayOff: todayOff, tomorrowOff: tomorrowOff,
                                                   time: time)
        return HomeMoment(period: period, isDayOff: todayOff, isAbsent: presence == .absent)
    }

    static func period(at now: Date, sunset: Date?, isDayOff: Bool, tomorrowOff: Bool, time: TimeContext) -> DayPeriod {
        let minutes = time.wallClock(of: now).minutesSinceMidnight
        if minutes < morningStart.minutesSinceMidnight { return .night }
        let morningEnd = isDayOff ? dayOffMorningEnd : officeMorningEnd
        if minutes < morningEnd.minutesSinceMidnight { return .morning }
        let night = tomorrowOff ? nightBeforeDayOff : nightBeforeOfficeDay.minutesSinceMidnight
        if minutes >= night { return .night }
        if minutes >= eveningStart(on: now, sunset: sunset, time: time) { return .evening }
        return .day
    }

    /// Début de la soirée en minutes depuis minuit.
    static func eveningStart(on day: Date, sunset: Date?, time: TimeContext) -> Int {
        guard let sunset, time.isSameDay(sunset, day) else { return fallbackEvening.minutesSinceMidnight }
        let lead = time.wallClock(of: sunset).minutesSinceMidnight - eveningLeadMinutes
        return min(latestEvening.minutesSinceMidnight, max(earliestEvening.minutesSinceMidnight, lead))
    }

    /// Le verdict des automatisations s'il est connu ; sans agenda lisible, le jour de la semaine suffit ici
    /// (contrairement à la lumière du matin, se tromper de mise en page ne coûte rien).
    static func isDayOff(_ day: Date, verdict: DayVerdict?, time: TimeContext) -> Bool {
        switch verdict {
        case .office: false
        case .weekend, .holiday, .status: true
        case .calendarUnavailable, nil: time.weekday(of: day).isWeekend
        }
    }
}
