import Foundation

/// Air et pollen gênants, réunis dans une seule pastille. Une seule couleur par pastille : chaque picto prend la
/// couleur de son propre niveau, et si les deux niveaux diffèrent, le moins grave reste neutre (jamais un picto
/// d'air en rouge parce que le pollen est fort).
struct HomeAirAlert: Hashable, Sendable {
    var air: AirQualityLevel?
    var pollen: PollenLevel?
    /// Niveau le plus grave : la couleur que demande la pastille.
    var level: SemanticTone
    /// Couleur de chaque picto ; nil : neutre.
    var airTone: SemanticTone?
    var pollenTone: SemanticTone?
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
        let airLevel = air.map(tone(_:))
        let pollenLevel = pollen.map { tone($0.risk) }
        guard let worst = [airLevel, pollenLevel].compactMap({ $0 }).max() else { return nil }
        return HomeAirAlert(air: air, pollen: pollen, level: worst,
                            airTone: airLevel == worst ? worst : nil,
                            pollenTone: pollenLevel == worst ? worst : nil)
    }

    static func pills(rain: RainOutlook?, air: HomeAirAlert?, foldedCount: Int) -> [HomeHeaderPill] {
        var pills: [HomeHeaderPill] = [.weather]
        if let rain { pills.append(.rain(rain)) }
        if let air { pills.append(.air(air)) }
        if foldedCount > 0 { pills.append(.folded(foldedCount)) }
        return pills
    }

    /// Air « Moyen » et « Dégradé » : alerte ; « Mauvais » et pire : danger.
    static func tone(_ air: AirQualityLevel) -> SemanticTone {
        air >= .poor ? .danger : .alert
    }

    /// Pollen modéré : alerte ; élevé : danger.
    static func tone(_ risk: PollenRisk) -> SemanticTone {
        risk >= .high ? .danger : .alert
    }
}
