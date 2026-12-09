import Foundation

/// Consignes de la page Plan : une ligne courte, lue d'un coup d'oeil.
enum PlanHint {
    /// Sous le plan dessiné, à côté de ses dimensions.
    static func text(unplaced: Int) -> String {
        switch unplaced {
        case ...0: "Toucher : allumer ou éteindre · Appui long : régler"
        case 1: "1 lampe hors du plan"
        default: "\(unplaced) lampes hors du plan"
        }
    }

    /// Au-dessus des tuiles de lampe d'une pièce : le toucher se devine, l'appui long non.
    static let lampTiles = "Appui long : régler"
}
