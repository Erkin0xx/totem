import CoreGraphics

/// Glissement sur un curseur vertical posé dans des pages qui défilent à l'horizontale (grand curseur de pièce du
/// Plan). L'axe est décidé une seule fois, après `decisionDistance` points de course : vertical si le geste monte ou
/// descend nettement plus qu'il ne glisse de côté (`verticalRatio`), sinon horizontal, et un geste jugé horizontal
/// ne touche plus jamais au curseur, même s'il remonte ensuite : c'est un balayage de page. Une fois vertical, il est
/// suivi de façon relative par `SliderDrag`, sans course morte au retour d'une butée ; la course qui a servi à
/// décider compte dans la valeur.
struct VerticalSliderDrag: Equatable, Sendable {
    enum Axis: Equatable, Sendable {
        case undecided, vertical, horizontal
    }

    static let decisionDistance: CGFloat = 10
    static let verticalRatio: CGFloat = 1.5

    private(set) var axis = Axis.undecided
    private var drag = SliderDrag()

    /// Nouvelle valeur (0 en bas, 1 en haut) pour une translation cumulée depuis le début du geste ; nil tant que
    /// l'axe n'est pas décidé, pour un geste horizontal, ou si la valeur ne change pas.
    mutating func move(value: Double, translation: CGSize, trackHeight: CGFloat) -> Double? {
        switch axis {
        case .horizontal:
            return nil
        case .undecided:
            axis = Self.axis(for: translation)
            guard axis == .vertical else { return nil }
        case .vertical:
            break
        }
        // Vers le haut, plus clair : la translation verticale d'UIKit croît vers le bas.
        return drag.move(value: value, translation: -translation.height, trackWidth: trackHeight)
    }

    /// Axe d'un geste d'après sa translation depuis le toucher : indécis sous `decisionDistance` points.
    static func axis(for translation: CGSize) -> Axis {
        guard hypot(translation.width, translation.height) >= decisionDistance else { return .undecided }
        return abs(translation.height) > verticalRatio * abs(translation.width) ? .vertical : .horizontal
    }

    /// Fin ou annulation du geste : la valeur à envoyer, ou nil si le geste n'a rien changé.
    mutating func finish(value: Double) -> Double? {
        defer { self = VerticalSliderDrag() }
        return drag.finish(value: value)
    }
}
