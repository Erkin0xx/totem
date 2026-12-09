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
