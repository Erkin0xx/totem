import Foundation

/// Couleur d'état (spécification 2.1), de la moins grave à la plus grave : `positif` (vert), `alerte` (orange),
/// `danger` (rouge).
enum SemanticTone: Int, CaseIterable, Comparable, Sendable {
    case positive, alert, danger

    static func < (lhs: SemanticTone, rhs: SemanticTone) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Au plus deux couleurs d'état sur un écran à un instant donné : si une troisième doit apparaître, l'élément
/// le moins grave repasse en neutre (spécification 2.1). On garde donc les deux couleurs les plus graves parmi
/// celles que demandent les éléments affichés.
enum ScreenColorBudget {
    static let maxTones = 2

    static func allowed(_ demanded: [SemanticTone]) -> Set<SemanticTone> {
        Set(Set(demanded).sorted(by: >).prefix(maxTones))
    }

    /// La couleur que l'élément peut garder ; nil : il passe en neutre.
    static func tone(_ wanted: SemanticTone?, allowed: Set<SemanticTone>?) -> SemanticTone? {
        guard let wanted else { return nil }
        guard let allowed else { return wanted }
        return allowed.contains(wanted) ? wanted : nil
    }
}

/// Couleurs d'état que demandent les cartes de l'accueil, pour les compter avant de les afficher.
enum HomeTones {
    /// Écart de consommation : baisse en `positif`, hausse en `alerte`, neutre s'il est nul (moins d'un demi-point)
    /// ou s'il compare une journée incomplète.
    static func energy(percent: Double?, isComparable: Bool) -> SemanticTone? {
        guard let percent, isComparable else { return nil }
        if percent > 0.5 { return .alert }
        if percent < -0.5 { return .positive }
        return nil
    }

    /// Perturbation du métro : importante en `danger`, sinon en `alerte`.
    static func disruption(_ importance: TransitImportance?) -> SemanticTone? {
        guard let importance else { return nil }
        return importance == .important ? .danger : .alert
    }

    /// Bacs : anneau `alerte` seulement le matin de la collecte.
    static func bins(isCollectionToday: Bool?) -> SemanticTone? {
        isCollectionToday == true ? .alert : nil
    }

    /// Lampes : pont injoignable, erreur ou pièce injoignable en `alerte`.
    static func lights(hasProblem: Bool) -> SemanticTone? {
        hasProblem ? .alert : nil
    }
}
