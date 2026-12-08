import Foundation

/// Mention d'actualité de la météo : heure de mise à jour, ou « hors ligne » quand les données datent.
enum WeatherFreshness {
    /// Au-delà, les données sont présentées comme anciennes même sans échec signalé (deux cycles manqués).
    static let staleAfter: TimeInterval = 35 * 60

    static func isOffline(status: FetchStatus, fetchedAt: Date, now: Date) -> Bool {
        if case .stale = status { return true }
        return now.timeIntervalSince(fetchedAt) > staleAfter
    }

    /// « Mis à jour à 14:05 », « Hors ligne, données de 14:05 », « Hors ligne, données d'hier 22:10 ».
    static func text(status: FetchStatus, fetchedAt: Date, now: Date, format: FrenchFormat) -> String {
        describe(status: status, fetchedAt: fetchedAt, now: now, format: format, clock: format.clock(fetchedAt))
    }

    /// Même mention pour VoiceOver, heure dite : « Hors ligne, données de 20 h 42 ».
    static func spokenText(status: FetchStatus, fetchedAt: Date, now: Date, format: FrenchFormat) -> String {
        describe(status: status, fetchedAt: fetchedAt, now: now, format: format, clock: format.spokenClock(fetchedAt))
    }

    private static func describe(status: FetchStatus, fetchedAt: Date, now: Date, format: FrenchFormat,
                                 clock: String) -> String {
        let offline = isOffline(status: status, fetchedAt: fetchedAt, now: now)
        switch format.time.daysBetween(fetchedAt, now) {
        case 0:
            return offline ? "Hors ligne, données de \(clock)" : "Mis à jour à \(clock)"
        case 1:
            return offline ? "Hors ligne, données d'hier \(clock)" : "Mis à jour hier à \(clock)"
        default:
            let day = format.dayMonth(fetchedAt)
            return offline ? "Hors ligne, données du \(day) \(clock)" : "Mis à jour le \(day) à \(clock)"
        }
    }

    /// Retour du bouton « Réessayer » : l'attente après un échec est annoncée plutôt que subie en silence.
    static func retryText(retryAt: Date?, now: Date) -> String {
        guard let retryAt, retryAt > now else { return "Nouvel essai en cours" }
        return "Nouvel essai dans \(Int(retryAt.timeIntervalSince(now).rounded(.up))) s"
    }

    /// Jour ou nuit à un instant, d'après le lever et le coucher du jour (repli quand `is_day` manque).
    static func isDaylight(at date: Date, days: [DayForecast], time: TimeContext) -> Bool {
        let sun = WeatherWindow.sun(on: date, in: days, time: time)
        guard let sunrise = sun.sunrise, let sunset = sun.sunset else {
            return (8..<18).contains(time.wallClock(of: date).hour)
        }
        return sunrise <= date && date < sunset
    }
}
