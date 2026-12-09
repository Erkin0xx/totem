import Foundation

/// Prochains anniversaires.
///
/// - Le jour même compte (« Aujourd'hui ») jusqu'à minuit.
/// - Né un 29 février : fêté le 28 février les années non bissextiles.
/// - Année inconnue : pas d'âge. Contacts range parfois une date sans année en 1604 : traitée comme inconnue.
enum BirthdayRules {
    static let defaultLimit = 3
    private static let yearlessMarker = 1604

    static func nextOccurrence(month: Int, day: Int, from now: Date, time: TimeContext) -> Date? {
        let today = time.startOfDay(now)
        let year = time.calendar.component(.year, from: today)
        for candidate in [year, year + 1] {
            guard let date = date(year: candidate, month: month, day: day, time: time) else { continue }
            if date >= today { return date }
        }
        return nil
    }

    static func upcoming(_ contacts: [ContactBirthday], now: Date, time: TimeContext,
                         limit: Int = defaultLimit) -> [Birthday] {
        let list = contacts.compactMap { contact -> Birthday? in
            guard let date = nextOccurrence(month: contact.month, day: contact.day, from: now, time: time) else {
                return nil
            }
            var age: Int?
            if let year = contact.year, year > yearlessMarker {
                let turning = time.calendar.component(.year, from: date) - year
                age = turning >= 0 ? turning : nil
            }
            return Birthday(id: contact.id, name: contact.name, date: date, age: age)
        }
        let french = Locale(identifier: "fr_FR")
        return Array(list.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.name.compare($1.name, options: [.caseInsensitive], range: nil, locale: french) == .orderedAscending
        }.prefix(limit))
    }

    /// Tous les anniversaires des `days` jours qui commencent aujourd'hui, sans limite de nombre : la bande des jours
    /// de l'accueil en montre un picto par anniversaire, deuxième semaine comprise.
    static func upcoming(_ contacts: [ContactBirthday], now: Date, time: TimeContext, withinDays days: Int) -> [Birthday] {
        let end = time.startOfDay(now, offsetDays: days)
        return upcoming(contacts, now: now, time: time, limit: .max).filter { $0.date < end }
    }

    private static func date(year: Int, month: Int, day: Int, time: TimeContext) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        var effectiveDay = day
        if month == 2 && day == 29 && !isLeap(year) { effectiveDay = 28 }
        let components = DateComponents(year: year, month: month, day: effectiveDay)
        guard components.isValidDate(in: time.calendar), let date = time.calendar.date(from: components) else {
            return nil
        }
        return time.startOfDay(date)
    }

    static func isLeap(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }
}
