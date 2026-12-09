import SwiftUI

/// État d'une tuile de lampe (une pièce ou une lampe).
enum LampTileState: Hashable, Sendable {
    case on
    /// Une partie des lampes allumées.
    case partial(lit: Int, total: Int)
    case off
    case unreachable

    /// Couleur d'une lampe blanche sans couleur (ambiance blanche).
    static let warmWhiteHex = "#FFF1DC"

    var isLit: Bool {
        switch self {
        case .on, .partial: true
        case .off, .unreachable: false
        }
    }
}
