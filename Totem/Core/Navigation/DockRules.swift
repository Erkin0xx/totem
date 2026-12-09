import CoreGraphics
import Foundation

/// Règles du dock en bas de l'écran (décision 028) : quand il se cache.
///
/// Comme le Dock d'iPadOS dans une app, il ne se montre que si on le demande : un toucher sur sa poignée ou un
/// glissement vers le haut depuis le bord bas (`DockSwipeRules`), jamais seul au changement de page : il ne vole pas
/// les touchers posés sur le bas des cartes. Il se cache après
/// `ScreensSettings.dockHideAfterSeconds` sans toucher, jamais sous le doigt. En mode Invité ou Bonne nuit, ni lui
/// ni sa poignée n'existent.
enum DockRules {
    static let defaultHideSeconds = 5
    /// Choix proposés dans les Réglages. Pas de « Jamais » : un dock toujours montré couvrirait le bas des cartes.
    static let hideChoices = [3, 5, 10, 20]
    /// Plancher du délai : en dessous, le dock disparaîtrait avant qu'on ait visé un bouton.
    static let minimumHideSeconds = 2
    /// Le menu lune ouvert ne dit pas quand il se ferme : le dock tient au moins ce temps après l'avoir ouvert.
    static let menuHoldSeconds: TimeInterval = 10

    /// Délai réglé, ramené au plancher ; une valeur nulle ou négative (réglage abîmé) reprend le défaut.
    static func hideDelay(seconds: Int) -> TimeInterval {
        guard seconds > 0 else { return TimeInterval(defaultHideSeconds) }
        return TimeInterval(max(minimumHideSeconds, seconds))
    }

    /// Libellé d'un choix du délai dans les Réglages.
    static func hideChoiceLabel(_ seconds: Int) -> String {
        "\(seconds) s"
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
}

/// Mouvement des pages (décision 028) : ressort doux sans rebond de 0,35 s, et rien d'animé avec « Réduire les
/// animations ».
enum PageMotion {
    /// Durée perçue du glissement d'une page à sa voisine, et de l'apparition du dock.
    static let duration: TimeInterval = 0.35
    /// Sans mouvement depuis ce délai, les pages sont arrêtées et leur verre revient.
    static let settleDelay: TimeInterval = 0.15
    /// Fondu du retour de l'aplat au verre, une fois les pages arrêtées.
    static let glassReturnDuration: TimeInterval = 0.15

    /// Comment aller d'une page à une autre quand le code la demande (dock, mode, retour à l'accueil).
    struct Plan: Equatable {
        /// Page posée sans animation avant de glisser : la voisine de la cible, du côté du départ. Nil quand
        /// la cible est déjà voisine, ou sans mouvement.
        var jump: Page?
        /// Glissement final d'une seule page ; faux avec « Réduire les animations ».
        var slides: Bool
    }

    static func distance(from: Page, to: Page) -> Int {
        guard let start = Page.allCases.firstIndex(of: from), let end = Page.allCases.firstIndex(of: to) else { return 0 }
        return abs(end - start)
    }

    static func plan(from: Page, to: Page, reduceMotion: Bool) -> Plan {
        guard from != to else { return Plan(jump: nil, slides: false) }
        guard !reduceMotion else { return Plan(jump: to, slides: false) }
        let pages = Page.allCases
        guard let start = pages.firstIndex(of: from), let end = pages.firstIndex(of: to) else {
            return Plan(jump: to, slides: false)
        }
        guard abs(end - start) > 1 else { return Plan(jump: nil, slides: true) }
        return Plan(jump: pages[end + (start < end ? -1 : 1)], slides: true)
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
    static let handleSize = CGSize(width: 96, height: 5)
    static let handleBottom: CGFloat = 8
    /// Zone tactile de la poignée : 60 pt de haut, la cible de la spécification. Elle mord de 40 pt sur le
    /// bas des pages, au centre ; les listes qui défilent gardent cette marge sous leur dernière ligne.
    static let handleTouchSize = CGSize(width: 200, height: 60)
    /// Marge basse des listes qui défilent jusqu'au bas d'une page (20 pt de marge de page en moins), pour que
    /// leur dernière ligne passe au-dessus de la zone de la poignée.
    static var handleClearance: CGFloat { handleTouchSize.height - 20 }

    static var height: CGFloat { buttonDiameter + verticalPadding * 2 }

    /// Une capsule de `buttons` boutons, un filet après les pages.
    static func width(buttons: Int) -> CGFloat {
        CGFloat(buttons) * slotWidth + separatorWidth + separatorGap * 2 + horizontalPadding * 2
    }

    /// Décalage du dock caché : entièrement sous le bord de l'écran, ombre comprise.
    static var hiddenOffset: CGFloat { height + bottomGap + 16 }
}
