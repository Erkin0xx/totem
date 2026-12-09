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

    /// Une feuille, une bulle ou un QR ouvert sur l'écran `origin` (nil : sur une page) se ferme dès que l'écran
    /// affiché n'est plus celui-là, ou quand le voile d'absence s'allume. Comparer à l'écran d'origine, et pas
    /// seulement au passage de « aucun écran » à « un écran », couvre les Réglages : Bonne nuit ou Invité les
    /// remplacent sans que l'écran passe jamais par nil.
    static func closesOverlay(origin: Screen?, screen: Screen?, isBlackout: Bool) -> Bool {
        isBlackout || screen != origin
    }
}

/// Passage d'un écran dédié à un autre (`RootView`). Les Réglages présentent eux-mêmes des QR en plein écran et des
/// confirmations : si Bonne nuit ou Invité les remplacent d'un coup, SwiftUI retire la vue des Réglages sans fermer
/// ce qu'elle présente, et le QR reste par-dessus tout, Bonne nuit ou Invité jamais affiché. L'écran qui présente
/// d'autres vues est donc d'abord fermé, avec tout ce qu'il présente, puis le suivant est présenté à la fin de la
/// fermeture. Les autres passages (Bonne nuit vers Invité) restent directs : pas d'étape où aucun écran n'est présenté.
/// Sous iOS 17.5, la présentation d'Invité s'anime malgré `disablesAnimations` et laisse voir le fond environ 0,4 s
/// (fond seul : `GuestRules.hidesPages` cache les pages), ce n'est pas une fuite.
enum ScreenSwap {
    /// Écran à présenter tout de suite ; nil le temps de fermer l'écran affiché.
    static func next(presented: Screen?, requested: Screen?) -> Screen? {
        guard let presented, let requested, presented != requested, hostsPresentations(presented) else {
            return requested
        }
        return nil
    }

    /// Tout écran qui gagne une feuille, une confirmation ou un plein écran doit passer à `true` ici (décision 023) :
    /// sinon Bonne nuit ou Invité le remplacent sans fermer ce qu'il présente. Le `switch` sans `default` force à
    /// trancher pour chaque nouvel écran.
    static func hostsPresentations(_ screen: Screen) -> Bool {
        switch screen {
        case .settings: true
        case .goodNight, .guest, .cooking, .energy, .shopping, .fireplace, .wakeAlarms: false
        }
    }
}
