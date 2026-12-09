import CoreGraphics

/// Lignes de pièces de la carte des lampes de l'accueil (décision 029) : rien n'est jamais rogné.
enum HomeLightsFit {
    /// Au-delà de ce nombre de pièces, la carte gagne un interrupteur général discret dans son en-tête ; en deçà,
    /// les interrupteurs des pièces suffisent.
    static let generalSwitchThreshold = 4

    static func showsGeneralSwitch(roomCount: Int) -> Bool {
        roomCount > generalSwitchThreshold
    }

    /// Lignes entières qui tiennent dans `height`, au moins une ; une hauteur infinie n'en limite pas le nombre.
    static func rowCapacity(height: CGFloat, rowHeight: CGFloat, spacing: CGFloat) -> Int {
        guard height.isFinite else { return .max }
        return max(1, Int((height + spacing + 0.5) / (rowHeight + spacing)))
    }

    /// Pièces affichées et restantes. Si toutes tiennent, toutes ; sinon la dernière ligne mène au plan : rien n'est
    /// caché sans le dire.
    static func visibleRooms(count: Int, capacity: Int) -> (shown: Int, more: Int) {
        guard count > capacity else { return (count, 0) }
        let shown = max(0, capacity - 1)
        return (shown, count - shown)
    }

    /// Hauteur des lignes qui tiennent dans `height` (toutes si `height` est nil) : un nombre entier de lignes.
    static func rowsHeight(count: Int, height: CGFloat?, rowHeight: CGFloat, spacing: CGFloat) -> CGFloat {
        let all = max(1, count)
        let rows = height.map { min(all, rowCapacity(height: $0, rowHeight: rowHeight, spacing: spacing)) } ?? all
        return CGFloat(rows) * (rowHeight + spacing) - spacing
    }
}
