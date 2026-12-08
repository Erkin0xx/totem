import Foundation

struct TVSettings: Codable, Equatable, Sendable {
    /// Totem prend l'écran externe (recopie AirPlay vers l'Apple TV) ; coupé, la télé recopie l'iPad.
    var isEnabled = true

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = c.value(.isEnabled, default: TVSettings().isEnabled)
    }
}

/// Étape affichée par le mode cuisine, publiée pour la télé.
struct CookingStep: Equatable, Sendable {
    var recipeId: Recipe.ID
    var index: Int
}

/// Ce que Totem montre sur la télé.
enum TVContent: Equatable, Sendable {
    /// Réglage coupé : Totem laisse l'écran externe à iOS.
    case disabled
    /// Bonne nuit, maison vide : rien n'éclaire le salon.
    case black
    case fireplace
    case cooking(CookingStep)
    case liveMatch([RugbyGame])
    /// Horloge, météo et ambiance du moment ; en mode Invité, rien de personnel.
    case ambient(isGuest: Bool)

    var label: String {
        switch self {
        case .disabled: "Rien, la télé recopie l'iPad"
        case .black: "Écran noir"
        case .fireplace: "Feu de bois"
        case .cooking: "Étape de la recette"
        case .liveMatch: "Match en direct"
        case .ambient(let isGuest): isGuest ? "Horloge et météo (Invité)" : "Horloge et météo"
        }
    }
}

/// État de la maison lu pour choisir le contenu de la télé.
struct TVInputs: Equatable, Sendable {
    var isEnabled = true
    var isGoodNight = false
    var isGuest = false
    var isAbsent = false
    var isBlackout = false
    var screen: Screen?
    var cookingStep: CookingStep?
    /// Matchs suivis en direct, déjà filtrés par `SportAgenda`.
    var liveGames: [RugbyGame] = []
}

enum TVRules {
    /// L'iPad 6 dessine aussi son propre écran : la télé ne demande jamais plus de 30 images par seconde.
    static let minimumFrameInterval = 1.0 / 30

    static func content(_ inputs: TVInputs) -> TVContent {
        guard inputs.isEnabled else { return .disabled }
        if inputs.isGoodNight { return .black }
        // En mode Invité, des gens sont là même si la présence dit la maison vide.
        if !inputs.isGuest, inputs.isAbsent || inputs.isBlackout { return .black }
        switch inputs.screen {
        case .fireplace:
            return .fireplace
        case .cooking(let id) where !inputs.isGuest:
            let index = inputs.cookingStep?.recipeId == id ? max(0, inputs.cookingStep?.index ?? 0) : 0
            return .cooking(CookingStep(recipeId: id, index: index))
        default:
            break
        }
        if !inputs.liveGames.isEmpty { return .liveMatch(Array(inputs.liveGames.prefix(2))) }
        return .ambient(isGuest: inputs.isGuest)
    }
}
