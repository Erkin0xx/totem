import Foundation

/// Textes des cartes de la vie administrative.
struct AdminFormat: Sendable {
    let format: FrenchFormat

    init(time: TimeContext) {
        format = FrenchFormat(time: time)
    }

    private var time: TimeContext { format.time }

    /// « Aujourd'hui », « Demain », « Dans 12 jours ».
    func countdown(_ days: Int) -> String {
        switch days {
        case ..<0: "Passée"
        case 0: "Aujourd'hui"
        case 1: "Demain"
        default: "Dans \(days) jours"
        }
    }

    /// « 6 décembre », avec l'année si elle n'est pas celle de `now` : « 6 janvier 2028 ».
    func day(_ date: Date, now: Date) -> String {
        let year = time.calendar.component(.year, from: date)
        let text = format.dayMonth(date)
        return year == time.calendar.component(.year, from: now) ? text : "\(text) \(year)"
    }

    /// « Du samedi 19 décembre au dimanche 3 janvier » (dernier jour de vacances, pas la reprise),
    /// « Vendredi 7 mai » pour un seul jour, « À partir du samedi 4 juillet » si seul le début est connu.
    func holidayRange(_ holiday: SchoolHoliday) -> String {
        let first = format.longDate(holiday.start).lowercased()
        if holiday.isStartOnly { return "À partir du \(first)" }
        let last = time.startOfDay(holiday.end, offsetDays: -1)
        if last <= holiday.start { return format.longDate(holiday.start) }
        return "Du \(first) au \(format.longDate(last).lowercased())"
    }

    /// « Reprise lundi 4 janvier ».
    func holidayReturn(_ holiday: SchoolHoliday) -> String {
        "Reprise \(format.longDate(holiday.end).lowercased())"
    }

    /// Ligne d'effort d'un objectif d'épargne.
    func savingsLine(_ progress: SavingsProgress, goal: SavingsGoal, now: Date) -> String {
        switch progress.state {
        case .reached:
            return "Objectif atteint"
        case .noDate:
            return "Reste \(format.euros(progress.remaining)), sans date cible"
        case .overdue:
            return "Date dépassée, reste \(format.euros(progress.remaining))"
        case .onTrack:
            let effort = format.euros((progress.monthlyEffort ?? 0).rounded(.up))
            let until = goal.targetDate.map { " jusqu'au \(day($0, now: now))" } ?? ""
            return "\(effort) par mois\(until)"
        }
    }
}

/// Saisie d'un montant au clavier : « 12,99 », « 12.99 », « 1 043 », « 9 € ». Deux décimales au plus,
/// pas de séparateur de milliers ponctué, pas d'exposant ni d'hexadécimal, moins d'un million.
enum AmountInput {
    static let maximum: Double = 1_000_000

    static func parse(_ text: String) -> Double? {
        let cleaned = String(text.replacingOccurrences(of: "€", with: "").filter { !$0.isWhitespace })
        guard cleaned.wholeMatch(of: /[0-9]+([.,][0-9]{1,2})?/) != nil,
              let value = Double(cleaned.replacingOccurrences(of: ",", with: ".")),
              value < maximum else { return nil }
        return value
    }

    /// Valeur affichée dans le champ : « 12,99 », « 216 ».
    static func text(_ value: Double) -> String {
        guard value.isFinite, value > 0 else { return "" }
        let rounded = (value * 100).rounded() / 100
        if let whole = Int(exactly: rounded) { return String(whole) }
        let style = FloatingPointFormatStyle<Double>.number
            .precision(.fractionLength(2))
            .grouping(.never)
            .locale(Locale(identifier: "fr_FR"))
        return rounded.formatted(style)
    }
}
