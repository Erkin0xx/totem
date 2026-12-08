import CoreGraphics

/// Place des tuiles et des scènes dans la carte des lampes de l'accueil : rien n'est jamais rogné.
enum HomeLightsFit {
    struct TileGrid: Equatable, Sendable {
        var columns: Int
        /// Rangées visibles d'un coup ; les suivantes défilent rangée par rangée.
        var visibleRows: Int
        /// Hauteur de la zone visible : un nombre entier de rangées.
        var height: CGFloat
    }

    /// Colonnes d'au moins `minWidth`, et autant de rangées entières que la hauteur en laisse (au moins une).
    static func tileGrid(count: Int, width: CGFloat, height: CGFloat, minWidth: CGFloat, tileHeight: CGFloat,
                         spacing: CGFloat) -> TileGrid {
        let columns = max(1, Int((width + spacing) / (minWidth + spacing)))
        let rowsNeeded = max(1, (count + columns - 1) / columns)
        let rowsThatFit = max(1, Int((height + spacing) / (tileHeight + spacing)))
        let rows = min(rowsNeeded, rowsThatFit)
        return TileGrid(columns: columns, visibleRows: rows, height: CGFloat(rows) * (tileHeight + spacing) - spacing)
    }

    /// Nombre de scènes affichées entières dans la largeur ; s'il en manque, la place de « … » est gardée.
    static func visibleScenes(widths: [CGFloat], available: CGFloat, spacing: CGFloat, moreWidth: CGFloat) -> Int {
        let all = widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1))
        if all <= available { return widths.count }
        var used = moreWidth
        var count = 0
        for width in widths {
            guard used + width + spacing <= available else { break }
            used += width + spacing
            count += 1
        }
        return count
    }
}
