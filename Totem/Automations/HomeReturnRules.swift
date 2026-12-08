import Foundation

/// Ce qui est à l'écran au moment de décider d'un retour à l'accueil.
struct HomeReturnState: Equatable, Sendable {
    var page: Page? = .home
    var screen: Screen?
    var isTimerRinging = false
    var isGoodNightMode = false
    var isGuestMode = false
}

/// Retour automatique à l'accueil après N minutes sans interaction (décision 020). L'accueil sert de
/// vue de repos : pas d'écran de veille, seule la luminosité change.
enum HomeReturnRules {
    static let defaultMinutes = 5

    /// Cuisine (mode cuisine ou recette affichée), minuteur qui sonne, Bonne nuit, Invité et cheminée
    /// restent à l'écran : on les regarde sans les toucher.
    static func isExempt(_ state: HomeReturnState) -> Bool {
        if state.isTimerRinging || state.isGoodNightMode || state.isGuestMode { return true }
        switch state.screen {
        case .cooking, .goodNight, .guest, .fireplace: return true
        case .settings, .wifiQR, .energy: return false
        case nil: return state.page == .recipes
        }
    }

    /// Vrai une fois par période d'inactivité : après `afterMinutes` sans interaction, hors exceptions.
    /// Le retour a lieu même déjà sur l'accueil, pour fermer une feuille restée ouverte.
    /// `lastReturn` empêche de le rejouer à chaque vérification. 0 ou moins : jamais.
    static func shouldReturn(now: Date, lastInteraction: Date, lastReturn: Date?, afterMinutes: Int,
                             state: HomeReturnState) -> Bool {
        guard afterMinutes > 0, !isExempt(state) else { return false }
        if let lastReturn, lastReturn >= lastInteraction { return false }
        return now.timeIntervalSince(lastInteraction) >= TimeInterval(afterMinutes) * 60
    }
}
