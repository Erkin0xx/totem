import CoreGraphics

/// Curseur suivi de façon relative, comme ceux d'Apple (volume « À l'écoute » du centre de contrôle et de l'écran
/// verrouillé) : on touche n'importe où, et le doigt déplace la valeur de ce qu'il parcourt, sans saut au point
/// touché. Le déplacement est compté depuis la position précédente et la valeur bornée à chaque pas : revenu d'une
/// butée, le doigt agit tout de suite, sans course morte.
enum SliderTracking {
    /// Valeur de 0 à 1 après un déplacement horizontal de `delta` points sur une piste de `trackWidth` points.
    static func value(_ value: Double, moved delta: CGFloat, trackWidth: CGFloat) -> Double {
        let start = clamped(value)
        guard trackWidth > 0, delta.isFinite else { return start }
        return clamped(start + Double(delta / trackWidth))
    }

    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1, max(0, value))
    }
}

/// Un geste sur le curseur : début au premier mouvement, un pas par mouvement, puis fin ou annulation.
///
/// La fin passe par le même chemin que l'annulation (geste coupé par un écran présenté, le bouton d'accueil ou le
/// Centre de contrôle) : le geste suivant repart de zéro, sans sauter de la translation du geste perdu.
struct SliderDrag: Equatable, Sendable {
    private(set) var isActive = false
    private(set) var lastTranslation: CGFloat = 0
    /// Vrai dès qu'un mouvement a changé la valeur : un toucher sans effet n'envoie rien.
    private(set) var hasChanged = false

    /// Nouvelle valeur pour une translation horizontale cumulée depuis le début du geste ; nil si elle ne change pas.
    mutating func move(value: Double, translation: CGFloat, trackWidth: CGFloat) -> Double? {
        if !isActive {
            isActive = true
            lastTranslation = 0
            hasChanged = false
        }
        let delta = translation - lastTranslation
        lastTranslation = translation
        let next = SliderTracking.value(value, moved: delta, trackWidth: trackWidth)
        guard next != value else { return nil }
        hasChanged = true
        return next
    }

    /// Fin ou annulation du geste. Rend la valeur à envoyer, ou nil si le geste n'a rien changé.
    mutating func finish(value: Double) -> Double? {
        defer { self = SliderDrag() }
        return isActive && hasChanged ? value : nil
    }
}
