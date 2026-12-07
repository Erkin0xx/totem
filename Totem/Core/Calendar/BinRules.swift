import Foundation

/// Rappel des poubelles : la veille de la collecte à partir de `reminderTime`, jusqu'au jour même à midi,
/// sauf si la collecte est marquée « fait ».
enum BinRules {
    static let collectionEnd = WallClock(hour: 12, minute: 0)

    static func reminder(_ settings: BinSettings, now: Date, time: TimeContext) -> BinReminder? {
        for offset in [0, 1] {
            let day = time.startOfDay(now, offsetDays: offset)
            let rules = settings.rules.filter { $0.weekday == time.weekday(of: day) }
            guard !rules.isEmpty, !isDone(day, settings, time: time) else { continue }
            let opens = time.date(on: time.startOfDay(day, offsetDays: -1), at: settings.reminderTime)
            let closes = time.date(on: day, at: collectionEnd)
            if opens <= now && now < closes {
                return BinReminder(collectionDay: day, rules: rules, isCollectionToday: offset == 0)
            }
        }
        return nil
    }

    static func isDone(_ day: Date, _ settings: BinSettings, time: TimeContext) -> Bool {
        settings.doneCollectionDays.contains { time.isSameDay($0, day) }
    }

    /// Jours « fait » après ajout de `day`, sans les jours déjà passés.
    static func markingDone(_ day: Date, in settings: BinSettings, now: Date, time: TimeContext) -> [Date] {
        let today = time.startOfDay(now)
        var days = settings.doneCollectionDays.map { time.startOfDay($0) }.filter { $0 >= today }
        let target = time.startOfDay(day)
        if !days.contains(target) { days.append(target) }
        return days.sorted()
    }
}
