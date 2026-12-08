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
        case .settings, .energy, .shopping, .wakeAlarms: return false
        case nil: return state.page == .recipes
        }
    }

    /// Vrai une fois par période d'inactivité : après `afterMinutes` sans activité (toucher ou navigation
    /// par le code), hors exceptions. Le retour a lieu même déjà sur l'accueil, pour fermer une feuille restée
    /// ouverte. `returnedFor` est le compteur d'activité au dernier retour : tant qu'il n'a pas bougé, le retour
    /// n'est pas rejoué, même si l'horloge recule. 0 minute ou moins : jamais.
    static func shouldReturn(now: Date, lastActivity: Date, activityCount: Int, returnedFor: Int?, afterMinutes: Int,
                             state: HomeReturnState) -> Bool {
        guard afterMinutes > 0, !isExempt(state), returnedFor != activityCount else { return false }
        return now.timeIntervalSince(lastActivity) >= TimeInterval(afterMinutes) * 60
    }
}
