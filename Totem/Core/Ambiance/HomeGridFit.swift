import CoreGraphics

/// Gabarit de l'accueil en verre noir : sous l'en-tête, deux rangées de même hauteur.
///
/// - Rangée 1 : les lampes dans l'emplacement large (`1.35fr`), puis une colonne étroite (`1fr`).
/// - Rangée 2 : trois colonnes égales. La première reçoit messages et agenda (colonne principale) ; les cartes
///   de la colonne secondaire vont dans la colonne étroite de la rangée 1 et dans les colonnes 2 et 3 de la rangée 2.
///
/// Chaque carte va dans la première colonne où elle tient ; les cartes datées du jour (anniversaire du jour,
/// bacs à sortir, match en direct) sont placées avant les autres. Dans une colonne, l'ordre de `HomeLayoutRules`
/// est gardé. Une colonne n'est étirée que si aucune carte repliée n'y tient. Ce qui ne tient nulle part est
/// replié, jamais coupé, et reste accessible depuis la pastille « +N » de l'en-tête ; une colonne vide cède sa
/// largeur, une rangée vide sa hauteur. Au plus `maxCards` cartes à l'écran (spécification, densité) : au-delà,
/// les dernières cartes qui coulent sont repliées même si elles tiendraient.
enum HomeGridFit {
    /// Cartes posées sur l'accueil au plus, en-tête non compris.
    static let maxCards = 7

    /// Cartes d'une colonne, dans l'ordre, avec leur hauteur finale et leur position depuis le haut de la colonne.
    struct Slot: Equatable, Sendable {
        var item: Int
        var y: CGFloat
        var height: CGFloat
    }

    /// Résultat du placement : les colonnes et les cartes repliées (non vides), dans l'ordre.
    struct Fit: Equatable, Sendable {
        var columns: [[Slot]]
        var folded: [Int]
    }

    /// Hauteurs des deux rangées sous l'en-tête.
    struct Rows: Equatable, Sendable {
        var firstRowHeight: CGFloat
        /// Haut de la rangée 2 sous le haut de la rangée 1 : 0 quand la rangée 1 est vide.
        var secondRowOffset: CGFloat
        /// Colonne principale (messages, agenda), première de la rangée 2.
        var mainHeight: CGFloat
        /// Colonnes où coulent les autres cartes : étroite de la rangée 1, puis colonnes 2 et 3 de la rangée 2.
        var flowHeights: [CGFloat]
    }

    /// Une rangée vide cède sa hauteur à l'autre ; deux rangées occupées gardent la même hauteur.
    static func rows(rowHeight: CGFloat, spacing: CGFloat, firstRowUsed: Bool, secondRowUsed: Bool) -> Rows {
        let tall = rowHeight * 2 + spacing
        if !secondRowUsed {
            return Rows(firstRowHeight: tall, secondRowOffset: rowHeight + spacing, mainHeight: rowHeight,
                        flowHeights: [tall, 0, 0])
        }
        if !firstRowUsed {
            return Rows(firstRowHeight: rowHeight, secondRowOffset: 0, mainHeight: tall, flowHeights: [0, tall, tall])
        }
        return Rows(firstRowHeight: rowHeight, secondRowOffset: rowHeight + spacing, mainHeight: rowHeight,
                    flowHeights: [rowHeight, rowHeight, rowHeight])
    }

    /// Hauteur minimale d'une carte souple ; en dessous, elle est repliée.
    static let flexibleMinimum: CGFloat = 140
    /// Une carte vide (rien à rappeler) mesure zéro et ne prend pas d'espacement.
    static let emptyThreshold: CGFloat = 0.5

    /// `ideals[i][c]` : hauteur idéale de la carte i dans la colonne c ; nil pour une carte souple (elle prend
    /// le reste, au moins `flexibleMinimum`) ; 0 pour une carte sans objet (masquée, ni placée ni repliée).
    /// `priority[i]` : carte datée du jour, placée avant les autres. `heights[c]` : hauteur de la colonne c.
    /// `limit` : cartes posées au plus ; les suivantes qui ont un objet sont repliées.
    static func fit(ideals: [[CGFloat?]], priority: [Bool] = [], heights: [CGFloat], spacing: CGFloat,
                    limit: Int = .max) -> Fit {
        let columnCount = heights.count
        var members = [[(item: Int, need: CGFloat, flexible: Bool)]](repeating: [], count: columnCount)
        var used = [CGFloat](repeating: 0, count: columnCount)
        var folded: [Int] = []
        var placedCount = 0
        let isPriority = { (item: Int) in priority.indices.contains(item) && priority[item] }
        let order = ideals.indices.filter(isPriority) + ideals.indices.filter { !isPriority($0) }
        items: for item in order {
            let row = ideals[item]
            var hasContent = false
            for column in 0..<columnCount {
                let ideal = row.indices.contains(column) ? row[column] : row.last ?? 0
                let need = ideal ?? flexibleMinimum
                guard need > emptyThreshold else { continue }
                hasContent = true
                guard placedCount < limit else { break }
                let gap: CGFloat = members[column].isEmpty ? 0 : spacing
                if used[column] + gap + need <= heights[column] + emptyThreshold {
                    members[column].append((item, need, ideal == nil))
                    used[column] += gap + need
                    placedCount += 1
                    continue items
                }
            }
            if hasContent { folded.append(item) }
        }
        let columns = members.enumerated().map { column, cards in
            stretch(cards.sorted { $0.item < $1.item }, height: heights[column], spacing: spacing)
        }
        return Fit(columns: columns, folded: folded.sorted())
    }

    /// Colonnes de même hauteur, sans priorité.
    static func columns(ideals: [[CGFloat?]], columnCount: Int, height: CGFloat, spacing: CGFloat) -> [[Slot]] {
        fit(ideals: ideals, heights: Array(repeating: height, count: columnCount), spacing: spacing).columns
    }

    /// Étire les cartes d'une colonne pour qu'elle soit pleine : le reste va aux cartes souples, sinon à parts égales.
    static func stretch(_ members: [(item: Int, need: CGFloat, flexible: Bool)], height: CGFloat,
                        spacing: CGFloat) -> [Slot] {
        guard !members.isEmpty else { return [] }
        let used = members.reduce(0) { $0 + $1.need } + spacing * CGFloat(members.count - 1)
        let extra = max(0, height - used)
        let flexibleCount = members.filter(\.flexible).count
        var y: CGFloat = 0
        return members.map { member in
            let share = flexibleCount > 0 ? (member.flexible ? extra / CGFloat(flexibleCount) : 0)
                                          : extra / CGFloat(members.count)
            let slot = Slot(item: member.item, y: y, height: member.need + share)
            y += slot.height + spacing
            return slot
        }
    }

    /// Hauteurs idéales mesurées pour des largeurs de colonnes données (voir `fit`).
    struct Ideals: Equatable, Sendable {
        /// Cartes qui coulent : colonne étroite de la rangée 1, puis colonnes 2 et 3 de la rangée 2.
        var flow: [[CGFloat?]]
        /// Colonne principale (messages, agenda), première de la rangée 2.
        var main: [[CGFloat?]]
    }

    /// Placement complet des deux rangées.
    struct Placement: Equatable, Sendable {
        /// Largeurs de mesure : colonne étroite de la rangée 1, puis les trois colonnes de la rangée 2.
        var measured: [CGFloat]
        var flow: Fit
        var main: Fit
        var rows: Rows
        /// Largeurs réelles : rangée 1 (emplacement large, étroite) et rangée 2 ; 0 pour une colonne vide.
        var first: [CGFloat]
        var second: [CGFloat]
        /// Largeur d'une colonne de la rangée 2 quand les trois sont occupées (pose des cartes repliées).
        var nominalColumnWidth: CGFloat

        var actual: [CGFloat] { [first[1]] + second }
    }

    /// Place les cartes de l'accueil. `measure(largeurs)` rend les hauteurs idéales pour les largeurs
    /// `[étroite, principale, colonne 2, colonne 3]`.
    ///
    /// Première mesure aux largeurs les plus étroites (toutes les colonnes occupées). Si une colonne vide a cédé
    /// sa largeur, les cartes sont posées plus larges qu'à la mesure : un texte sur deux lignes tiendrait sur une
    /// et laisserait un vide. Le placement est donc refait aux largeurs réelles et gardé s'il occupe les mêmes
    /// largeurs ; sinon on garde la première mesure, plus étroite, qui laisse du vide mais ne coupe rien.
    static func placement(total: CGFloat, rowHeight: CGFloat, spacing: CGFloat, firstRow: [CGFloat],
                          secondRow: [CGFloat], hasWide: Bool, flowPriority: [Bool],
                          maxCards: Int = HomeGridFit.maxCards, measure: ([CGFloat]) -> Ideals) -> Placement {
        let narrow = widths(total: total, fractions: firstRow, used: [true, true], spacing: spacing)[1]
        let column = widths(total: total, fractions: secondRow, used: [true, true, true], spacing: spacing)[0]

        func place(_ measured: [CGFloat]) -> Placement {
            let ideals = measure(measured)
            func mainFit(_ height: CGFloat) -> Fit {
                fit(ideals: ideals.main, heights: [height], spacing: spacing)
            }
            // Les lampes et la colonne principale passent d'abord ; les cartes qui coulent prennent ce qui reste.
            func flowFit(_ heights: [CGFloat], after main: Fit) -> Fit {
                let placedMain = main.columns.reduce(0) { $0 + $1.count }
                let budget = max(0, maxCards - (hasWide ? 1 : 0) - placedMain)
                return fit(ideals: ideals.flow, priority: flowPriority, heights: heights, spacing: spacing,
                           limit: budget)
            }
            let mainAlone = mainFit(rowHeight)
            let flowAlone = flowFit(Array(repeating: rowHeight, count: 3), after: mainAlone).columns
            let layoutRows = Self.rows(rowHeight: rowHeight, spacing: spacing,
                                       firstRowUsed: hasWide || !flowAlone[0].isEmpty,
                                       secondRowUsed: !mainAlone.columns[0].isEmpty
                                           || !flowAlone[1].isEmpty || !flowAlone[2].isEmpty)
            let mainResult = mainFit(layoutRows.mainHeight)
            let flowResult = flowFit(layoutRows.flowHeights, after: mainResult)
            let first = widths(total: total, fractions: firstRow, used: [hasWide, !flowResult.columns[0].isEmpty],
                               spacing: spacing)
            let secondColumns = [mainResult.columns[0], flowResult.columns[1], flowResult.columns[2]]
            let second = widths(total: total, fractions: secondRow, used: secondColumns.map { !$0.isEmpty },
                                spacing: spacing)
            return Placement(measured: measured, flow: flowResult, main: mainResult, rows: layoutRows, first: first,
                             second: second, nominalColumnWidth: column)
        }

        let nominal = place([narrow, column, column, column])
        guard !isMeasuredAtActualWidths(measured: nominal.measured, actual: nominal.actual) else { return nominal }
        let remeasured = place(remeasureWidths(measured: nominal.measured, actual: nominal.actual))
        return isMeasuredAtActualWidths(measured: remeasured.measured, actual: remeasured.actual) ? remeasured : nominal
    }

    /// Vrai si chaque colonne occupée (largeur réelle non nulle) est posée à la largeur où ses cartes ont été mesurées.
    static func isMeasuredAtActualWidths(measured: [CGFloat], actual: [CGFloat]) -> Bool {
        zip(measured, actual).allSatisfy { measured, actual in actual == 0 || abs(measured - actual) < 0.5 }
    }

    /// Largeurs de la seconde mesure : la largeur réelle des colonnes occupées, la première mesure pour les autres.
    static func remeasureWidths(measured: [CGFloat], actual: [CGFloat]) -> [CGFloat] {
        zip(measured, actual).map { measured, actual in actual > 0 ? actual : measured }
    }

    /// Largeurs des colonnes d'une rangée selon leurs parts ; une colonne inutilisée vaut 0 et cède sa place.
    static func widths(total: CGFloat, fractions: [CGFloat], used: [Bool], spacing: CGFloat) -> [CGFloat] {
        let shown = zip(fractions, used).filter(\.1).map(\.0)
        guard !shown.isEmpty else { return fractions.map { _ in 0 } }
        let available = total - spacing * CGFloat(shown.count - 1)
        let sum = shown.reduce(0, +)
        return zip(fractions, used).map { fraction, isUsed in
            guard isUsed else { return 0 }
            return shown.count == 1 ? available : available * fraction / sum
        }
    }
}
