import CoreGraphics
import Foundation

/// Règles du dock en bas de l'écran (décision 028) : quand il se montre, quand il se cache.
///
/// Il se cache seul après `ScreensSettings.dockHideAfterSeconds` sans toucher, jamais sous le doigt ; il réapparaît
/// au changement de page et d'un toucher sur la poignée. En mode Invité ou Bonne nuit, il ne se montre pas.
enum DockRules {
    static let defaultHideSeconds = 5
    /// Choix proposés dans les Réglages. Pas de « Jamais » : un dock toujours montré couvrirait le bas des cartes.
    static let hideChoices = [3, 5, 10, 20]
    /// Plancher du délai : en dessous, le dock disparaîtrait avant qu'on ait visé un bouton.
    static let minimumHideSeconds = 2
    /// Le menu lune ouvert ne dit pas quand il se ferme : le dock tient au moins ce temps après l'avoir ouvert.
    static let menuHoldSeconds: TimeInterval = 10
    /// Écart maximal entre la dernière activité notée par le routeur et un changement de page fait par
    /// quelqu'un. Le retour automatique à l'accueil ne note pas d'activité : son écart compte en minutes.
    static let activityTolerance: TimeInterval = 1

    /// Délai réglé, ramené au plancher ; une valeur nulle ou négative (réglage abîmé) reprend le défaut.
    static func hideDelay(seconds: Int) -> TimeInterval {
        guard seconds > 0 else { return TimeInterval(defaultHideSeconds) }
        return TimeInterval(max(minimumHideSeconds, seconds))
    }

    /// Le dock et sa poignée n'existent pas en mode Invité (les pages d'Erki sont cachées) ni en Bonne nuit.
    static func isAllowed(isGuestActive: Bool, isGoodNightActive: Bool) -> Bool {
        !isGuestActive && !isGoodNightActive
    }

    /// Date à laquelle le dock se cache, comptée depuis le dernier toucher ou la dernière apparition.
    static func hideDate(lastActivity: Date, delay: TimeInterval, holdUntil: Date? = nil) -> Date {
        max(lastActivity.addingTimeInterval(delay), holdUntil ?? .distantPast)
    }

    /// Vrai quand le dock doit se cacher : délai écoulé, aucun doigt dessus, pas épinglé (VoiceOver, Debug).
    static func shouldHide(now: Date, lastActivity: Date, delay: TimeInterval, holdUntil: Date? = nil,
                           isTouching: Bool, isPinned: Bool) -> Bool {
        guard !isTouching, !isPinned else { return false }
        return now >= hideDate(lastActivity: lastActivity, delay: delay, holdUntil: holdUntil)
    }

    /// Le retour automatique à l'accueil change la page sans activité : personne n'est devant l'écran.
    static func isAutomaticPageChange(lastActivity: Date, now: Date) -> Bool {
        abs(now.timeIntervalSince(lastActivity)) > activityTolerance
    }

    /// Un changement de page montre le dock, sauf retour automatique ou mode qui l'interdit.
    static func revealsOnPageChange(isAutomatic: Bool, isAllowed: Bool) -> Bool {
        isAllowed && !isAutomatic
    }
}

/// Mouvement des pages et du dock (décision 028) : ressort doux sans rebond, autour de 0,35 s, et rien d'animé
/// avec « Réduire les animations ».
enum PageMotion {
    /// Durée perçue du passage d'une page à sa voisine, et de l'apparition du dock.
    static let baseDuration: TimeInterval = 0.35
    /// Durée la plus longue, pour traverser toutes les pages.
    static let maximumDuration: TimeInterval = 0.5
    /// Sans mouvement depuis ce délai, les pages sont arrêtées et leur verre revient.
    static let settleDelay: TimeInterval = 0.15

    enum Style: Equatable {
        /// Défilement en ressort jusqu'à la page.
        case slide(duration: TimeInterval)
        /// Changement sans mouvement (« Réduire les animations »).
        case immediate
    }

    static func distance(from: Page, to: Page) -> Int {
        guard let start = Page.allCases.firstIndex(of: from), let end = Page.allCases.firstIndex(of: to) else { return 0 }
        return abs(end - start)
    }

    /// Un peu plus long pour une page lointaine, sans dépasser `maximumDuration`.
    static func duration(distance: Int) -> TimeInterval {
        min(maximumDuration, baseDuration + 0.025 * TimeInterval(max(0, distance - 1)))
    }

    static func style(from: Page, to: Page, reduceMotion: Bool) -> Style {
        reduceMotion ? .immediate : .slide(duration: duration(distance: distance(from: from, to: to)))
    }

    /// Pages traversées sans s'arrêter lors d'un défilement lancé par le dock : elles ne sont pas dessinées
    /// (le fond fixe passe à leur place), pour ne pas construire six pages en 0,4 s sur l'A10.
    static func isSkipped(_ page: Page, from: Page, to: Page) -> Bool {
        guard let index = Page.allCases.firstIndex(of: page), let start = Page.allCases.firstIndex(of: from),
              let end = Page.allCases.firstIndex(of: to) else { return false }
        return index > min(start, end) && index < max(start, end)
    }
}

/// Dimensions du dock (spécification « liquid glass noir », 5.5 et 5.8, à l'horizontale).
enum DockMetrics {
    /// Rond de chaque bouton ; la page affichée y est en blanc plein.
    static let buttonDiameter: CGFloat = 56
    /// Écart vertical autour des ronds : 56 + 2 x 10 = 76, capsule de rayon 38 concentrique aux ronds des bouts.
    static let verticalPadding: CGFloat = 10
    /// Pas d'un bouton : rond de 56 et écart de 8. La zone tactile couvre le pas sur toute la hauteur (64 x 76).
    static let slotWidth: CGFloat = 64
    /// Bord du dock : le premier rond commence à 10 du bord, comme en haut et en bas.
    static let horizontalPadding: CGFloat = (verticalPadding * 2 + buttonDiameter - slotWidth) / 2
    /// Filet entre les pages et les autres boutons, avec son écart de chaque côté.
    static let separatorWidth: CGFloat = 1
    static let separatorGap: CGFloat = 8
    /// Écart entre le dock et le bord bas de l'écran.
    static let bottomGap: CGFloat = 12
    /// Poignée du dock caché, dans la marge basse des pages.
    static let handleSize = CGSize(width: 80, height: 5)
    static let handleBottom: CGFloat = 8
    /// Zone tactile de la poignée : 44 pt, le plancher de la spécification. Elle mord de 24 pt sur le bas
    /// des pages, dans le remplissage des cartes.
    static let handleTouchSize = CGSize(width: 240, height: 44)

    static var height: CGFloat { buttonDiameter + verticalPadding * 2 }

    /// Une capsule de `buttons` boutons, un filet après les pages.
    static func width(buttons: Int) -> CGFloat {
        CGFloat(buttons) * slotWidth + separatorWidth + separatorGap * 2 + horizontalPadding * 2
    }

    /// Décalage du dock caché : entièrement sous le bord de l'écran, ombre comprise.
    static var hiddenOffset: CGFloat { height + bottomGap + 24 }
}
