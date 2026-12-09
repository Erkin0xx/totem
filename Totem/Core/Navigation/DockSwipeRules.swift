import CoreGraphics

/// Révélation du dock par un glissement vers le haut depuis le bas de l'écran (décision 028, révision du point 6).
///
/// Le glissement part de la bande du bord bas, sur toute la largeur, ou de la zone tactile de la poignée. La bande
/// est la marge basse des pages : aucune carte n'y descend, et un glissement commencé sur une carte ne fait rien. Le
/// dock suit le doigt, puis s'ouvre au relâcher s'il est monté assez haut ou s'il a été lancé vers le haut.
enum DockSwipeRules {
    /// Hauteur de la bande du bord bas où le glissement peut commencer : la marge des pages, sous toutes les cartes.
    static let edgeBand: CGFloat = 20
    /// Part de la course au-delà de laquelle le dock s'ouvre au relâcher.
    static let openProgress: CGFloat = 0.4
    /// Vitesse verticale (pt/s) d'un coup de pouce : vers le haut, il ouvre même sur une courte course ; vers le bas,
    /// il renvoie le dock.
    static let flickVelocity: CGFloat = 500

    /// Course du doigt sur laquelle le dock passe de caché, sous le bord, à sa place.
    static var travel: CGFloat { DockMetrics.hiddenOffset }

    /// Vrai si un toucher posé en `point` peut commencer le glissement, sur un écran de `size` : bande du bord bas
    /// sur toute la largeur, ou zone tactile de la poignée, centrée en bas.
    static func startsInZone(_ point: CGPoint, in size: CGSize) -> Bool {
        guard size.width > 0, size.height > 0, point.x >= 0, point.x <= size.width,
              point.y >= 0, point.y <= size.height else { return false }
        if point.y >= size.height - edgeBand { return true }
        let handle = DockMetrics.handleTouchSize
        return point.y >= size.height - handle.height && abs(point.x - size.width / 2) <= handle.width / 2
    }

    /// Le geste ne commence que vers le haut, plus vertical qu'horizontal : un balayage de page le laisse passer.
    static func begins(translation: CGSize) -> Bool {
        translation.height < 0 && abs(translation.height) > abs(translation.width)
    }

    /// Avancée du dock, de 0 (caché) à 1 (à sa place), pour la translation verticale du doigt (négative vers le haut).
    static func progress(translationY: CGFloat) -> CGFloat {
        guard translationY.isFinite, travel > 0 else { return 0 }
        return min(1, max(0, -translationY / travel))
    }

    /// Décision au relâcher : un coup de pouce l'emporte, sinon il faut être monté de `openProgress` de la course.
    static func shouldOpen(translationY: CGFloat, velocityY: CGFloat) -> Bool {
        if velocityY <= -flickVelocity { return translationY < 0 }
        if velocityY >= flickVelocity { return false }
        return progress(translationY: translationY) >= openProgress
    }
}
