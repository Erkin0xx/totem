import Foundation

/// État de l'écran externe (la télé, par la recopie AirPlay) et de ce que l'iPad lui confie.
@MainActor
@Observable
final class ExternalDisplayController {
    /// Taille en points de l'écran relié ; nil sans écran externe.
    private(set) var connectedSize: CGSize?
    /// Étape montrée par le mode cuisine, pour que la télé suive.
    var cookingStep: CookingStep?
    /// Une fenêtre de Totem est posée sur la télé (écran relié et réglage actif).
    var hasWindow = false {
        didSet { if !hasWindow { isShowingFireplace = false } }
    }
    /// La télé dessine le feu ; l'écran Cheminée de l'iPad fige alors le sien.
    var isShowingFireplace = false

    var isConnected: Bool { connectedSize != nil }

    func didConnect(size: CGSize) {
        connectedSize = size
        Log.app.info("Écran externe relié : \(Int(size.width)) x \(Int(size.height)) pt")
    }

    func didDisconnect() {
        connectedSize = nil
        Log.app.info("Écran externe débranché")
    }
}

extension AppServices {
    /// Contenu de la télé à `now` : les matchs en direct dépendent de l'heure.
    func tvContent(at now: Date) -> TVContent {
        let sport = sport.data
        return TVRules.content(TVInputs(
            isEnabled: settings.value.tv.isEnabled,
            isGoodNight: modes.isActive(.goodNight) || router.screen == .goodNight,
            isGuest: modes.isActive(.guest) || router.screen == .guest,
            isBlackout: router.isBlackout,
            screen: router.screen,
            cookingStep: externalDisplay.cookingStep,
            liveGames: SportAgenda.followedGames(sport.rugbyGames).filter { SportAgenda.isLive($0, now: now) }
        ))
    }
}
