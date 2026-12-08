import Foundation

/// Classes de l'indice européen de qualité de l'air (EAQI), bornes basses incluses.
enum AirQualityLevel: Int, CaseIterable, Comparable, Sendable {
    case good, fair, moderate, poor, veryPoor, extremelyPoor

    var label: String {
        switch self {
        case .good: "Bon"
        case .fair: "Moyen"
        case .moderate: "Dégradé"
        case .poor: "Mauvais"
        case .veryPoor: "Très mauvais"
        case .extremelyPoor: "Extrêmement mauvais"
        }
    }

    /// Nil si la valeur est absente, non finie ou négative.
    static func level(_ aqi: Double?) -> AirQualityLevel? {
        guard let aqi, aqi.isFinite, aqi >= 0 else { return nil }
        switch aqi {
        case ..<20: return .good
        case ..<40: return .fair
        case ..<60: return .moderate
        case ..<80: return .poor
        case ..<100: return .veryPoor
        default: return .extremelyPoor
        }
    }

    static func < (lhs: AirQualityLevel, rhs: AirQualityLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Niveau de risque d'un pollen.
///
/// Seuils en grains par m³ repris de l'échelle du National Allergy Bureau (AAAAI), par famille :
/// - arbres (aulne, bouleau, olivier) : faible dès 1, modéré dès 15, élevé dès 90 ;
/// - graminées : faible dès 1, modéré dès 5, élevé dès 20 ;
/// - herbacées (armoise, ambroisie) : faible dès 1, modéré dès 10, élevé dès 50.
/// Sous 1 grain par m³ (hors saison, valeur nulle ou absente), aucun risque n'est affiché.
enum PollenRisk: Int, CaseIterable, Comparable, Sendable {
    case none, low, moderate, high

    var label: String {
        switch self {
        case .none: "Nul"
        case .low: "Faible"
        case .moderate: "Modéré"
        case .high: "Élevé"
        }
    }

    static func thresholds(for kind: PollenKind) -> (moderate: Double, high: Double) {
        switch kind {
        case .alder, .birch, .olive: (15, 90)
        case .grass: (5, 20)
        case .mugwort, .ragweed: (10, 50)
        }
    }

    static func level(_ kind: PollenKind, value: Double) -> PollenRisk {
        guard value.isFinite, value >= 1 else { return .none }
        let limits = thresholds(for: kind)
        if value >= limits.high { return .high }
        if value >= limits.moderate { return .moderate }
        return .low
    }

    static func < (lhs: PollenRisk, rhs: PollenRisk) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Pastilles air et pollen de l'accueil : rien tant que tout va bien. L'air apparaît à partir de « Moyen »,
/// le pollen à partir d'un risque modéré ; la couleur dit le niveau.
enum HomeAirBadges {
    static func air(_ air: AirQuality?) -> AirQualityLevel? {
        guard let level = air?.level, level >= .fair else { return nil }
        return level
    }

    /// Pollens à partir d'un risque modéré, du plus gênant au moins gênant (page Météo).
    static func pollens(_ air: AirQuality?) -> [PollenLevel] {
        air?.notablePollens.filter { $0.risk >= .moderate } ?? []
    }

    /// Pollen le plus gênant, s'il atteint un risque modéré.
    static func pollen(_ air: AirQuality?) -> PollenLevel? {
        guard let top = air?.notablePollens.first, top.risk >= .moderate else { return nil }
        return top
    }
}
