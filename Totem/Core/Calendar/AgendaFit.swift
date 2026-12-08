import CoreGraphics

/// Lignes de l'agenda de l'accueil : seulement des lignes entières, jamais une ligne coupée en bas.
/// Si tout ne tient pas, la liste s'arrête sur une ligne entière et finit par « +N » (événements non affichés).
enum AgendaFit {
    /// Une ligne de la liste : un événement, ou le titre d'un groupe (« Demain »).
    struct Line: Equatable, Sendable {
        var height: CGFloat
        var isEvent: Bool
    }

    struct Result: Equatable, Sendable {
        /// Nombre de lignes affichées depuis le début de la liste.
        var shownLines: Int
        /// Événements non affichés, annoncés par « +N » ; 0 : pas de « +N ».
        var hiddenEvents: Int
    }

    /// `available` : hauteur de la zone de liste. `moreHeight` : hauteur de la ligne « +N ». `maxEvents` : au plus
    /// autant d'événements affichés (la spécification en garde 4 sur une carte pleine). Un titre de groupe n'est
    /// jamais affiché seul en bas de liste, sans au moins un de ses événements.
    static func fit(_ lines: [Line], available: CGFloat, spacing: CGFloat, moreHeight: CGFloat,
                    maxEvents: Int) -> Result {
        let totalEvents = lines.filter(\.isEvent).count
        if totalEvents <= maxEvents, height(of: lines[...], spacing: spacing) <= available + tolerance {
            return Result(shownLines: lines.count, hiddenEvents: 0)
        }
        var shown = 0
        var shownEvents = 0
        var used: CGFloat = 0
        for line in lines {
            if line.isEvent && shownEvents == maxEvents { break }
            let gap: CGFloat = shown == 0 ? 0 : spacing
            // La ligne « +N » doit tenir après celle-ci.
            guard used + gap + line.height + spacing + moreHeight <= available + tolerance else { break }
            used += gap + line.height
            shown += 1
            if line.isEvent { shownEvents += 1 }
        }
        while shown > 0, !lines[shown - 1].isEvent {
            shown -= 1
        }
        let hidden = totalEvents - lines[..<shown].filter(\.isEvent).count
        if hidden > 0, moreHeight > available + tolerance {
            return Result(shownLines: 0, hiddenEvents: 0)
        }
        return Result(shownLines: shown, hiddenEvents: hidden)
    }

    private static let tolerance: CGFloat = 0.5

    private static func height(of lines: ArraySlice<Line>, spacing: CGFloat) -> CGFloat {
        guard !lines.isEmpty else { return 0 }
        return lines.reduce(0) { $0 + $1.height } + spacing * CGFloat(lines.count - 1)
    }
}
