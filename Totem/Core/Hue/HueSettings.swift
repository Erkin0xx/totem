import Foundation

struct HueSettings: Codable, Equatable, Sendable {
    var bridgeHost: String?
    var bridgeId: String?
    /// Lampe de la cuisine qui clignote à la fin d'un minuteur.
    var kitchenLightId: String?
    /// Prise Hue qui alimente le chargeur de l'iPad.
    var chargerPlugId: String?
    /// Pièces affichées sur l'accueil, dans l'ordre. Vide : toutes.
    var homeRoomIds: [String] = []
    /// Les deux modes de l'accueil (décision 029), dans l'ordre des boutons ; nil : choix automatique
    /// (`HomeModeRules.modes`).
    var homeModeSceneIds: [String?] = [nil, nil]
    /// Dimensions du rectangle de l'appartement sur la page Plan, en mètres.
    var planWidth: Double = HueSettings.defaultPlanWidth
    var planDepth: Double = HueSettings.defaultPlanDepth

    static let defaultPlanWidth = 12.0
    static let defaultPlanDepth = 8.0
    static let planSizeRange = 3.0...50.0

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bridgeHost = c.value(.bridgeHost, default: nil)
        bridgeId = c.value(.bridgeId, default: nil)
        kitchenLightId = c.value(.kitchenLightId, default: nil)
        chargerPlugId = c.value(.chargerPlugId, default: nil)
        homeRoomIds = c.value(.homeRoomIds, default: [])
        let stored: [String?]? = c.value(.homeModeSceneIds, default: nil)
        let legacy = try? decoder.container(keyedBy: LegacyKeys.self)
        homeModeSceneIds = Self.modes(stored: stored, legacySceneIds: legacy?.value(.homeSceneIds, default: nil))
        planWidth = c.value(.planWidth, default: Self.defaultPlanWidth)
        planDepth = c.value(.planDepth, default: Self.defaultPlanDepth)
    }

    /// Scènes mises en avant sur l'accueil avant les modes (décision 029), relues une fois.
    private enum LegacyKeys: String, CodingKey {
        case homeSceneIds
    }

    /// Modes à la lecture : ceux enregistrés s'il y en a un de réglé, sinon les deux premières scènes choisies pour
    /// l'ancienne rangée de scènes, sinon le choix automatique. L'ancienne clé n'est pas réécrite : elle disparaît à
    /// la première sauvegarde des réglages.
    static func modes(stored: [String?]?, legacySceneIds: [String]?) -> [String?] {
        if let stored, stored.contains(where: { $0 != nil }) || (legacySceneIds ?? []).isEmpty { return stored }
        let legacy = Array((legacySceneIds ?? []).prefix(HomeModeRules.modeCount)).map { Optional($0) }
        return legacy + Array(repeating: nil, count: HomeModeRules.modeCount - legacy.count)
    }
}
