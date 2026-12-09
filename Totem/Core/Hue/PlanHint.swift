import Foundation

/// Consigne de la page Plan, dans l'en-tête à côté de « Placer les lampes » : une ligne courte, lue d'un coup d'oeil.
enum PlanHint {
    static func text(unplaced: Int) -> String {
        switch unplaced {
        case ...0: "Toucher : allumer ou éteindre · Appui long : régler"
        case 1: "1 lampe hors du plan"
        default: "\(unplaced) lampes hors du plan"
        }
    }
}
