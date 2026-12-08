import Foundation

/// Textes de l'écran Bonne nuit : détail d'une étape et phrases lues par VoiceOver.
enum GoodNightStepText {
    /// Probabilité de pluie à partir de laquelle le parapluie s'affiche pour le lendemain.
    static let rainThreshold = 30

    static func detail(_ state: GoodNightRoutine.StepState) -> String? {
        switch state {
        case .pending: nil
        case .done(let text), .skipped(let text), .failed(let text): text.nonEmptyTrimmed
        }
    }

    /// « Étape 1, Lumières en fondu, faite : 3 lampes ».
    static func spoken(_ step: GoodNightRoutine.Step, number: Int, state: GoodNightRoutine.StepState) -> String {
        let status = switch state {
        case .pending: "à venir"
        case .done: "faite"
        case .skipped: "passée"
        case .failed: "en échec"
        }
        let head = "Étape \(number), \(step.label), \(status)"
        return detail(state).map { "\(head) : \($0)" } ?? head
    }

    /// « Demain : 11° au plus, 4° au moins, pluie probable ».
    static func spokenForecast(_ day: DayForecast, format: FrenchFormat) -> String {
        var parts = ["\(format.temperature(day.maxC)) au plus", "\(format.temperature(day.minC)) au moins"]
        if let rain = day.precipitationProbabilityMax, rain >= rainThreshold {
            parts.append("pluie probable")
        }
        return "Météo : " + parts.joined(separator: ", ")
    }
}
