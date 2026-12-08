import Foundation

/// Sens de l'écart avec la semaine précédente, tel que l'écran Énergie le colore.
enum EnergyTrend: Equatable, Sendable {
    /// Moins consommé : flèche vers le bas, en positif.
    case down
    /// Plus consommé : flèche vers le haut, en alerte.
    case up
    /// Moins d'un demi-point d'écart : neutre.
    case flat

    static let threshold = 0.5

    /// Nil sans comparaison possible : pas de semaine précédente, ou une des deux journées incomplète.
    /// L'écran n'affiche alors aucun signe de tendance, pas même « = ».
    static func of(_ summary: EnergySummary) -> EnergyTrend? {
        guard let percent = summary.deltaPercent, summary.isComparable else { return nil }
        if percent > threshold { return .up }
        if percent < -threshold { return .down }
        return .flat
    }

    var symbol: String {
        switch self {
        case .down: "arrow.down.right"
        case .up: "arrow.up.right"
        case .flat: "equal"
        }
    }
}

extension EnergyDay {
    /// Début de la demi-heure la plus chargée, mise en avant sur la courbe ; la première en cas d'égalité.
    var peakSlot: Date? {
        guard hasCurve, let peak = points.max(by: { $0.watts < $1.watts }), peak.watts > 0 else { return nil }
        return points.first { $0.watts == peak.watts }?.start
    }
}

extension EnergyFormat {
    /// Sépare « 12,4 kWh » en « 12,4 » et « kWh », pour poser l'unité plus petite à côté du chiffre.
    static func valueAndUnit(_ text: String) -> (value: String, unit: String) {
        guard let space = text.lastIndex(of: "\u{00A0}") else { return (text, "") }
        return (String(text[..<space]), String(text[text.index(after: space)...]))
    }
}
