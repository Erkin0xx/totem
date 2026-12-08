import CoreGraphics

/// Place des tuiles et des scènes dans la carte des lampes de l'accueil : rien n'est jamais rogné.
enum HomeLightsFit {
    struct TileGrid: Equatable, Sendable {
        var columns: Int
        /// Rangées entières qui tiennent dans la carte.
        var visibleRows: Int
        /// Hauteur de la zone visible : un nombre entier de rangées.
        var height: CGFloat
    }

    /// Colonnes d'au moins `minWidth`, et autant de rangées entières que la hauteur en laisse (au moins une).
    /// Les pièces sont réparties sur toutes les rangées qui tiennent, avec le moins de colonnes qu'il faut : la
    /// nuit, la carte prend toute la largeur et cinq pièces sur une seule rangée laissaient une bande vide sous
    /// les tuiles ; sur deux rangées de trois, la zone est remplie.
    static func tileGrid(count: Int, width: CGFloat, height: CGFloat, minWidth: CGFloat, tileHeight: CGFloat,
                         spacing: CGFloat) -> TileGrid {
        let maxColumns = max(1, Int((width + spacing) / (minWidth + spacing)))
        let rowsThatFit = max(1, Int((height + spacing) / (tileHeight + spacing)))
        let balanced = (max(1, count) + rowsThatFit - 1) / rowsThatFit
        let columns = min(maxColumns, max(1, balanced))
        let rowsNeeded = max(1, (count + columns - 1) / columns)
        let rows = min(rowsNeeded, rowsThatFit)
        return TileGrid(columns: columns, visibleRows: rows, height: CGFloat(rows) * (tileHeight + spacing) - spacing)
    }

    /// Tuiles affichées et pièces restantes. Si toutes tiennent dans les rangées visibles, toutes ; sinon la
    /// dernière place devient une tuile « +N » (qui ouvre le plan) : rien n'est caché sans le dire.
    static func visibleTiles(count: Int, grid: TileGrid) -> (shown: Int, more: Int) {
        let capacity = grid.columns * grid.visibleRows
        guard count > capacity else { return (count, 0) }
        let shown = max(0, capacity - 1)
        return (shown, count - shown)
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
