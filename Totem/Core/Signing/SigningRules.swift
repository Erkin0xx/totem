import Foundation

/// Règles d'affichage de l'expiration du profil (compte gratuit : 7 jours).
enum SigningRules {
    /// Le bandeau apparaît à J-2, à l'instant près, et reste affiché une fois le profil expiré.
    static let warningInterval: TimeInterval = 2 * 86_400

    static func shouldWarn(expiration: Date?, now: Date) -> Bool {
        guard let expiration else { return false }
        return expiration.timeIntervalSince(now) <= warningInterval
    }

    /// Instants futurs où le bandeau change : début de l'alerte, chaque minuit du fuseau tant que
    /// l'alerte dure (« demain » devient « aujourd'hui »), puis l'expiration. Prévu pour une
    /// `TimelineView(.explicit(...))`, à recalculer quand la date d'expiration change.
    static func bannerRefreshDates(expiration: Date?, now: Date, time: TimeContext) -> [Date] {
        guard let expiration, expiration > now else { return [] }
        let start = expiration.addingTimeInterval(-warningInterval)
        var dates: [Date] = []
        if start > now {
            dates.append(start)
        }
        var midnight = time.startOfDay(max(now, start), offsetDays: 1)
        while midnight < expiration {
            dates.append(midnight)
            midnight = time.startOfDay(midnight, offsetDays: 1)
        }
        dates.append(expiration)
        return dates
    }

    static func isExpired(_ expiration: Date, now: Date) -> Bool {
        expiration <= now
    }

    /// Texte du bandeau, nil s'il n'y a pas lieu d'alerter. Une seule ligne : il doit rester court.
    static func bannerMessage(expiration: Date?, now: Date, format: FrenchFormat) -> String? {
        guard let expiration, shouldWarn(expiration: expiration, now: now) else { return nil }
        if isExpired(expiration, now: now) {
            return "Le profil de Totem a expiré. Rafraîchir dans SideStore."
        }
        let day = format.relativeDay(expiration, now: now).lowercased()
        return "Le profil de Totem expire \(day) à \(format.clock(expiration)). Rafraîchir dans SideStore."
    }

    /// « Expire le mardi 9 décembre à 14:32 », « A expiré le lundi 8 décembre à 9:05 ».
    static func expirationText(_ expiration: Date, now: Date, format: FrenchFormat) -> String {
        let when = "\(format.longDate(expiration).lowercased()) à \(format.clock(expiration))"
        return isExpired(expiration, now: now) ? "A expiré le \(when)" : "Expire le \(when)"
    }

    /// « 4 jours et 3 h », « 1 jour », « 5 h », « Moins d'une heure », « Expiré ». Arrondi à la
    /// minute, pour qu'un profil de 7 jours lu une seconde après coup n'affiche pas « 6 jours et 23 h ».
    static func remainingText(expiration: Date, now: Date) -> String {
        let seconds = expiration.timeIntervalSince(now)
        guard seconds > 0 else { return "Expiré" }
        let totalHours = Int((seconds / 60).rounded()) / 60
        guard totalHours > 0 else { return "Moins d'une heure" }
        let days = totalHours / 24
        let hours = totalHours % 24
        guard days > 0 else { return "\(hours) h" }
        let dayText = days == 1 ? "1 jour" : "\(days) jours"
        return hours > 0 ? "\(dayText) et \(hours) h" : dayText
    }
}

/// Version et numéro de build lus dans l'Info.plist.
struct AppVersion: Equatable, Sendable {
    var version: String
    var build: String

    init(version: String, build: String) {
        self.version = version
        self.build = build
    }

    init(infoDictionary: [String: Any]?) {
        version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        build = infoDictionary?["CFBundleVersion"] as? String ?? "?"
    }

    /// « 0.1.0 (12) ».
    var text: String { "\(version) (\(build))" }
}
