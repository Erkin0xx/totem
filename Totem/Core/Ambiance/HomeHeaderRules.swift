import Foundation

/// Gravité d'une gêne de l'en-tête : `alerte` (orange) ou `danger` (rouge).
enum HomeAlertLevel: Int, Comparable, Sendable {
    case alert, danger

    static func < (lhs: HomeAlertLevel, rhs: HomeAlertLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Air et pollen gênants, réunis dans une seule pastille : le picto de chacun, la couleur du plus grave
/// (une seule couleur sémantique par pastille).
struct HomeAirAlert: Hashable, Sendable {
    var air: AirQualityLevel?
    var pollen: PollenLevel?
    var level: HomeAlertLevel
}

/// Pastilles de l'en-tête, dans l'ordre d'affichage.
enum HomeHeaderPill: Hashable, Sendable {
    case weather
    case rain(RainOutlook)
    case air(HomeAirAlert)
    /// Cartes repliées par le gabarit : « +N ».
    case folded(Int)
}

/// En-tête de l'accueil : horloge, date et au plus quatre pastilles (spécification, densité). Météo toujours,
/// pluie si elle arrive dans l'heure, une seule pastille pour l'air et le pollen, « +N » s'il y a des cartes
/// repliées. Quatre au plus par construction : la pastille « +N » ne peut pas être écartée, elle est la seule
/// entrée des cartes repliées.
enum HomeHeaderRules {
    static let maxPills = 4

    /// Nil tant que ni l'air ni le pollen ne gênent (`HomeAirBadges`).
    static func airAlert(air: AirQualityLevel?, pollen: PollenLevel?) -> HomeAirAlert? {
        let levels = [air.map(level(_:)), pollen.map { level($0.risk) }].compactMap { $0 }
        guard let worst = levels.max() else { return nil }
        return HomeAirAlert(air: air, pollen: pollen, level: worst)
    }

    static func pills(rain: RainOutlook?, air: HomeAirAlert?, foldedCount: Int) -> [HomeHeaderPill] {
        var pills: [HomeHeaderPill] = [.weather]
        if let rain { pills.append(.rain(rain)) }
        if let air { pills.append(.air(air)) }
        if foldedCount > 0 { pills.append(.folded(foldedCount)) }
        return pills
    }

    /// Air « Moyen » et « Dégradé » : alerte ; « Mauvais » et pire : danger.
    static func level(_ air: AirQualityLevel) -> HomeAlertLevel {
        air >= .poor ? .danger : .alert
    }

    /// Pollen modéré : alerte ; élevé : danger.
    static func level(_ risk: PollenRisk) -> HomeAlertLevel {
        risk >= .high ? .danger : .alert
    }
}
