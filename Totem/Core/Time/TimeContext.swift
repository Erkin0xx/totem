import Foundation

enum Weekday: Int, CaseIterable, Codable, Sendable, Identifiable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .monday: "Lundi"
        case .tuesday: "Mardi"
        case .wednesday: "Mercredi"
        case .thursday: "Jeudi"
        case .friday: "Vendredi"
        case .saturday: "Samedi"
        case .sunday: "Dimanche"
        }
    }

    var shortName: String {
        switch self {
        case .monday: "Lun."
        case .tuesday: "Mar."
        case .wednesday: "Mer."
        case .thursday: "Jeu."
        case .friday: "Ven."
        case .saturday: "Sam."
        case .sunday: "Dim."
        }
    }

    var isWeekend: Bool { self == .saturday || self == .sunday }

    /// `Calendar.component(.weekday)` compte de 1 (dimanche) à 7 (samedi).
    init(calendarWeekday: Int) {
        self = calendarWeekday == 1 ? .sunday : Weekday(rawValue: calendarWeekday - 1) ?? .monday
    }
}

struct WallClock: Hashable, Sendable, Codable {
    var hour: Int
    var minute: Int

    init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    var minutesSinceMidnight: Int { hour * 60 + minute }
}

/// Calendrier et fuseau de la maison. Toute règle métier passe par ici, jamais par `TimeZone.current`.
struct TimeContext: Sendable {
    let timeZone: TimeZone
    let calendar: Calendar

    static let paris = TimeContext(timeZone: TimeZone(identifier: "Europe/Paris")!)

    init(timeZone: TimeZone) {
        self.timeZone = timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "fr_FR")
        calendar.firstWeekday = 2
        self.calendar = calendar
    }

    func startOfDay(_ date: Date, offsetDays: Int = 0) -> Date {
        let start = calendar.startOfDay(for: date)
        guard offsetDays != 0 else { return start }
        let shifted = calendar.date(byAdding: .day, value: offsetDays, to: start) ?? start
        return calendar.startOfDay(for: shifted)
    }

    /// Instant d'une heure murale un jour donné. Heure inexistante au passage à l'heure d'été :
    /// l'instant suivant valide ; heure doublée à l'automne : la première occurrence.
    func date(on day: Date, at time: WallClock) -> Date {
        let start = calendar.startOfDay(for: day)
        var components = calendar.dateComponents([.year, .month, .day], from: start)
        components.hour = time.hour
        components.minute = time.minute
        components.second = 0
        return calendar.date(from: components)
            ?? calendar.nextDate(
                after: start,
                matching: DateComponents(hour: time.hour, minute: time.minute),
                matchingPolicy: .nextTime,
                repeatedTimePolicy: .first,
                direction: .forward
            )
            ?? start
    }

    func wallClock(of date: Date) -> WallClock {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return WallClock(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }

    func weekday(of date: Date) -> Weekday {
        Weekday(calendarWeekday: calendar.component(.weekday, from: date))
    }

    /// Écart en jours civils dans le fuseau, pas en tranches de 24 h.
    func daysBetween(_ from: Date, _ to: Date) -> Int {
        calendar.dateComponents([.day], from: startOfDay(from), to: startOfDay(to)).day ?? 0
    }

    func isSameDay(_ a: Date, _ b: Date) -> Bool {
        calendar.isDate(a, inSameDayAs: b)
    }

    func dayInterval(containing date: Date) -> DateInterval {
        let start = startOfDay(date)
        return DateInterval(start: start, end: startOfDay(date, offsetDays: 1))
    }

    /// Sortie ISO 8601 avec décalage local, par exemple `2026-12-07T09:30:00+01:00`.
    func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = timeZone
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}
