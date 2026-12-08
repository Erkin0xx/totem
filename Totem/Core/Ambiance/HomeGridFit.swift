import CoreGraphics

/// Gabarit de l'accueil en verre noir : sous l'en-tête, deux rangées de même hauteur.
///
/// - Rangée 1 : les lampes dans l'emplacement large (`1.35fr`), puis une colonne étroite (`1fr`).
/// - Rangée 2 : trois colonnes égales. La première reçoit messages et agenda (colonne principale) ; les cartes
///   de la colonne secondaire coulent, dans l'ordre, dans la colonne étroite de la rangée 1 puis dans les
///   colonnes 2 et 3 de la rangée 2.
///
/// Une colonne reçoit une carte pleine ou plusieurs demi-cartes, étirées pour la remplir. Ce qui ne tient pas
/// est replié, jamais coupé ; une colonne vide cède sa largeur aux autres de sa rangée.
enum HomeGridFit {
    /// Cartes d'une colonne, dans l'ordre, avec leur hauteur finale et leur position depuis le haut de la colonne.
    struct Slot: Equatable, Sendable {
        var item: Int
        var y: CGFloat
        var height: CGFloat
    }

    /// Hauteur minimale d'une carte souple ; en dessous, elle est repliée.
    static let flexibleMinimum: CGFloat = 140
    /// Une carte vide (rien à rappeler) mesure zéro et ne prend pas d'espacement.
    static let emptyThreshold: CGFloat = 0.5

    /// Répartit les cartes dans les colonnes, dans l'ordre, sans revenir en arrière.
    /// `ideals[i][c]` : hauteur idéale de la carte i dans la colonne c ; nil pour une carte souple (elle prend
    /// le reste, au moins `flexibleMinimum`) ; 0 pour une carte sans objet (masquée).
    static func columns(ideals: [[CGFloat?]], columnCount: Int, height: CGFloat, spacing: CGFloat) -> [[Slot]] {
        var members = [[(item: Int, need: CGFloat, flexible: Bool)]](repeating: [], count: columnCount)
        var used = [CGFloat](repeating: 0, count: columnCount)
        var column = 0
        items: for (item, row) in ideals.enumerated() {
            while column < columnCount {
                let ideal = row.indices.contains(column) ? row[column] : row.last ?? 0
                let need = ideal ?? flexibleMinimum
                guard need > emptyThreshold else { continue items }
                let gap: CGFloat = members[column].isEmpty ? 0 : spacing
                if used[column] + gap + need <= height + emptyThreshold {
                    members[column].append((item, need, ideal == nil))
                    used[column] += gap + need
                    continue items
                }
                // Trop haute pour une colonne vide : repliée, la colonne reste ouverte aux suivantes.
                if members[column].isEmpty { continue items }
                column += 1
            }
            break
        }
        return members.map { stretch($0, height: height, spacing: spacing) }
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
