import Foundation

/// Captures du simulateur : avec `-TotemMoment`, l'accueil s'affiche à une heure réaliste du moment demandé
/// (7:30, 13:00, 19:30, 23:00) au lieu de l'heure du Mac. On ne touche pas à l'horloge : on choisit un fuseau
/// dont l'heure murale, au lancement, est celle-là. Sert seulement en Debug (`ServiceEnvironment.launchTime`).
enum DemoWallClock {
    /// Heure de démo d'un moment, en minutes depuis minuit.
    static func minutes(for period: DayPeriod) -> Int {
        switch period {
        case .morning: 7 * 60 + 30
        case .day: 13 * 60
        case .evening: 19 * 60 + 30
        case .night: 23 * 60
        }
    }

    /// Décalage (secondes, à la minute près, entre -12 h et +14 h) qui fait lire `minutes` à l'instant `now`.
    static func offset(showing minutes: Int, at now: Date) -> Int {
        let seconds = Int(now.timeIntervalSince1970.rounded(.down))
        let utcMinutes = ((seconds / 60) % 1440 + 1440) % 1440
        var offset = minutes - utcMinutes
        if offset > 14 * 60 { offset -= 1440 }
        if offset < -12 * 60 { offset += 1440 }
        return offset * 60
    }

    static func timeZone(for period: DayPeriod, at now: Date) -> TimeZone? {
        TimeZone(secondsFromGMT: offset(showing: minutes(for: period), at: now))
    }
}
