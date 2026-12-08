import Foundation

/// Arrondi façon JavaScript (`Math.round`) : à mi-chemin, vers plus l'infini (-2,5 donne -2).
func jsRound(_ value: Double) -> Double {
    (value + 0.5).rounded(.down)
}

/// Formats d'affichage en français. Noms de jours et de mois écrits en dur pour un rendu
/// identique quelle que soit la langue de l'appareil.
struct FrenchFormat: Sendable {
    let time: TimeContext

    static let paris = FrenchFormat(time: .paris)

    private static let months = [
        "janvier", "février", "mars", "avril", "mai", "juin",
        "juillet", "août", "septembre", "octobre", "novembre", "décembre",
    ]

    /// « Dimanche 6 décembre », « Vendredi 1er janvier ».
    func longDate(_ date: Date) -> String {
        let parts = time.calendar.dateComponents([.day, .month], from: date)
        let day = parts.day ?? 1
        let month = Self.months[(parts.month ?? 1) - 1]
        return "\(time.weekday(of: date).name) \(dayNumber(day)) \(month)"
    }

    /// « 6 décembre ».
    func dayMonth(_ date: Date) -> String {
        let parts = time.calendar.dateComponents([.day, .month], from: date)
        return "\(dayNumber(parts.day ?? 1)) \(Self.months[(parts.month ?? 1) - 1])"
    }

    /// 24 h, heure sans zéro : « 21:42 », « 9:05 », « 0:00 ».
    func clock(_ date: Date) -> String {
        let wall = time.wallClock(of: date)
        return "\(wall.hour):\(String(format: "%02d", wall.minute))"
    }

    /// Heure dite par VoiceOver : « 9 h 05 », « 14 h », « 0 h 30 ».
    func spokenClock(_ date: Date) -> String {
        let wall = time.wallClock(of: date)
        return wall.minute == 0 ? "\(wall.hour) h" : "\(wall.hour) h \(String(format: "%02d", wall.minute))"
    }

    /// « Aujourd'hui », « Demain », « Hier », sinon « Mardi 8 » ou « Mar. 8 ».
    func relativeDay(_ date: Date, now: Date, short: Bool = false) -> String {
        switch time.daysBetween(now, date) {
        case 0: return "Aujourd'hui"
        case 1: return "Demain"
        case -1: return "Hier"
        default:
            let weekday = time.weekday(of: date)
            let day = time.calendar.component(.day, from: date)
            return "\(short ? weekday.shortName : weekday.name) \(day)"
        }
    }

    /// « Journée » ou heure de début.
    func eventTime(start: Date, isAllDay: Bool) -> String {
        isAllDay ? "Journée" : clock(start)
    }

    /// « En ce moment » si en cours (hors journée), sinon « Demain 9:30 » ; journée : jour seul.
    func eventWhen(start: Date, end: Date, isAllDay: Bool, now: Date) -> String {
        if !isAllDay && start <= now && now < end {
            return "En ce moment"
        }
        let day = relativeDay(start, now: now, short: true)
        return isAllDay ? day : "\(day) \(clock(start))"
    }

    /// « m:ss », « h:mm:ss » au-delà d'une heure, secondes tronquées ; négatif ou NaN : « 0:00 ».
    func trackTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return "\(hours):\(String(format: "%02d", minutes)):\(String(format: "%02d", secs))"
        }
        return "\(minutes):\(String(format: "%02d", secs))"
    }

    /// « 9° », jamais « -0° ».
    func temperature(_ celsius: Double) -> String {
        let rounded = Int(jsRound(celsius))
        return "\(rounded == 0 ? 0 : rounded)°"
    }

    /// « 70 % » avec une espace insécable.
    func percent(_ value: Double) -> String {
        "\(Int(jsRound(value)))\u{00A0}%"
    }

    /// « 4,2 » avec une décimale et la virgule française.
    func decimal(_ value: Double, fractionDigits: Int = 1) -> String {
        let style = FloatingPointFormatStyle<Double>.number
            .precision(.fractionLength(fractionDigits))
            .locale(Locale(identifier: "fr_FR"))
        return value.formatted(style)
    }

    private func dayNumber(_ day: Int) -> String {
        day == 1 ? "1er" : "\(day)"
    }
}

/// Position sur durée, bornée à [0, 1] ; 0 si la durée est absente ou nulle.
func progressRatio(position: Double, duration: Double?) -> Double {
    guard let duration, duration > 0, position.isFinite else { return 0 }
    return min(1, max(0, position / duration))
}
