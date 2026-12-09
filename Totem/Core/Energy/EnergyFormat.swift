import Foundation

/// Textes affichés pour l'énergie, en français.
struct EnergyFormat: Sendable {
    let format: FrenchFormat

    init(time: TimeContext) {
        format = FrenchFormat(time: time)
    }

    private static let minus = "\u{2212}"

    /// « 12,4 kWh ».
    func kWh(_ value: Double) -> String {
        "\(format.decimal(value))\u{00A0}kWh"
    }

    /// « 2,50 € ».
    func euros(_ value: Double) -> String {
        "\(format.decimal(value, fractionDigits: 2))\u{00A0}€"
    }

    /// « 850 W » sous 1 kW, sinon « 3,2 kW ».
    func power(_ watts: Double) -> String {
        watts < 1000 ? "\(Int(jsRound(watts)))\u{00A0}W" : "\(format.decimal(watts / 1000))\u{00A0}kW"
    }

    /// « +8 % », « −12 % », « 0 % ».
    func signedPercent(_ value: Double) -> String {
        let rounded = Int(jsRound(abs(value)))
        guard rounded != 0 else { return "0\u{00A0}%" }
        return "\(value > 0 ? "+" : Self.minus)\(rounded)\u{00A0}%"
    }

    /// « +1,3 kWh », « −0,8 kWh ».
    func signedKWh(_ value: Double) -> String {
        let text = format.decimal(abs(value))
        guard text != format.decimal(0) else { return kWh(0) }
        return "\(value > 0 ? "+" : Self.minus)\(text)\u{00A0}kWh"
    }

    /// Prix réglé : « 0,2016 €/kWh ».
    func price(_ value: Double) -> String {
        "\(format.decimal(value, fractionDigits: 4))\u{00A0}€/kWh"
    }

    /// Libellé du jour affiché : « Hier », sinon « Samedi 5 ».
    func dayLabel(_ day: Date, now: Date) -> String {
        format.relativeDay(day, now: now)
    }

    /// Jour de comparaison : « Dim. 29 ».
    func referenceLabel(_ day: Date, now: Date) -> String {
        format.relativeDay(day, now: now, short: true)
    }

    /// Jour de comparaison dans une phrase : « mardi 1er », « dimanche 29 ».
    func referenceDay(_ day: Date) -> String {
        let number = format.time.calendar.component(.day, from: day)
        return "\(format.time.weekday(of: day).name.lowercased()) \(number == 1 ? "1er" : String(number))"
    }

    /// Écart de la carte Consommation : « −11 % par rapport au mardi 1er ».
    func gapText(_ percent: Double, reference: Date) -> String {
        "\(signedPercent(percent)) par rapport au \(referenceDay(reference))"
    }

    /// Écart en kWh vu depuis le jour affiché : « Hier : 1,5 kWh de moins », « Hier : autant ».
    func deltaText(_ delta: Double, dayLabel: String) -> String {
        let amount = format.decimal(abs(delta))
        guard amount != format.decimal(0) else { return "\(dayLabel) : autant" }
        return "\(dayLabel) : \(amount)\u{00A0}kWh de \(delta > 0 ? "plus" : "moins")"
    }

    /// Plage d'une demi-heure : « 19:30 à 20:00 ».
    func slot(_ start: Date) -> String {
        "\(format.clock(start)) à \(format.clock(start.addingTimeInterval(EnergyDayBuilder.slotSeconds)))"
    }

    /// Demi-heures manquantes : « 3 demi-heures manquantes ».
    func missing(_ slots: Int) -> String {
        slots == 1 ? "1 demi-heure manquante" : "\(slots) demi-heures manquantes"
    }

    /// Phrase de comparaison pour VoiceOver et le détail : « 8 % de moins que dimanche 29 novembre ».
    func comparisonSentence(_ summary: EnergySummary) -> String? {
        guard let reference = summary.reference, let percent = summary.deltaPercent else { return nil }
        let rounded = Int(jsRound(abs(percent)))
        let when = format.longDate(reference.date).lowercased()
        if rounded == 0 { return "Autant que \(when)" }
        return "\(rounded) % de \(percent > 0 ? "plus" : "moins") que \(when)"
    }
}
