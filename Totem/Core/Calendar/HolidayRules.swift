import Foundation

/// Jours fériés de métropole calculés localement, repli quand l'API est injoignable.
enum HolidayRules {
    /// Dimanche de Pâques (comput grégorien, algorithme dit « anonyme » de Meeus, Jones et Butcher).
    static func easterSunday(year: Int) -> (month: Int, day: Int) {
        let a = year % 19
        let b = year / 100
        let c = year % 100
        let d = b / 4
        let e = b % 4
        let f = (b + 8) / 25
        let g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4
        let k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = (h + l - 7 * m + 114) % 31 + 1
        return (month, day)
    }

    static func computed(year: Int, time: TimeContext) -> [Holiday] {
        func day(_ month: Int, _ day: Int) -> Date? {
            time.calendar.date(from: DateComponents(year: year, month: month, day: day)).map { time.startOfDay($0) }
        }
        let easter = easterSunday(year: year)
        guard let easterDate = day(easter.month, easter.day) else { return [] }
        func afterEaster(_ days: Int) -> Date { time.startOfDay(easterDate, offsetDays: days) }
        let list: [(Date?, String)] = [
            (day(1, 1), "1er janvier"),
            (afterEaster(1), "Lundi de Pâques"),
            (day(5, 1), "1er mai"),
            (day(5, 8), "8 mai"),
            (afterEaster(39), "Ascension"),
            (afterEaster(50), "Lundi de Pentecôte"),
            (day(7, 14), "14 juillet"),
            (day(8, 15), "Assomption"),
            (day(11, 1), "Toussaint"),
            (day(11, 11), "11 novembre"),
            (day(12, 25), "Jour de Noël"),
        ]
        return list.compactMap { date, name in date.map { Holiday(date: $0, name: name) } }.sorted { $0.date < $1.date }
    }

    /// Réponse de calendrier.api.gouv.fr : `{"2026-01-01": "1er janvier", ...}`. Rangée par année.
    static func parseAPI(_ data: Data, time: TimeContext) throws -> [Int: [Holiday]] {
        let raw = try JSONDecoder().decode([String: String].self, from: data)
        var years: [Int: [Holiday]] = [:]
        for (key, name) in raw {
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3,
                  let date = time.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
                continue
            }
            years[parts[0], default: []].append(Holiday(date: time.startOfDay(date), name: name))
        }
        return years.mapValues { $0.sorted { $0.date < $1.date } }
    }
}
