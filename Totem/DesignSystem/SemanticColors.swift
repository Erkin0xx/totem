import SwiftUI

extension EnvironmentValues {
    /// Couleurs d'état permises sur l'écran (`ScreenColorBudget`) ; nil : pas de limite (hors de l'accueil).
    @Entry var allowedTones: Set<SemanticTone>?
}

extension ThemeColors {
    func color(_ tone: SemanticTone) -> Color {
        switch tone {
        case .positive: positive
        case .alert: warning
        case .danger: danger
        }
    }

    /// La couleur de l'état demandé s'il reste permis sur l'écran, sinon `neutral`.
    func color(_ wanted: SemanticTone?, allowed: Set<SemanticTone>?, neutral: Color) -> Color {
        ScreenColorBudget.tone(wanted, allowed: allowed).map(color(_:)) ?? neutral
    }
}
