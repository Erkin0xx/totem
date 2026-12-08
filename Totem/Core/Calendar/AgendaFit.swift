import CoreGraphics

/// Lignes de l'agenda de l'accueil : seulement des lignes entières, jamais une ligne coupée en bas.
/// Ce qui ne tient pas est compté (« +N » dans l'en-tête de la carte) : la liste garde toute sa hauteur.
enum AgendaFit {
    /// Une ligne de la liste : un événement, ou le titre d'un groupe (« Demain »).
    struct Line: Equatable, Sendable {
        var height: CGFloat
        var isEvent: Bool
    }

    struct Result: Equatable, Sendable {
        /// Nombre de lignes affichées depuis le début de la liste.
        var shownLines: Int
        /// Événements non affichés ; 0 : pas de « +N ».
        var hiddenEvents: Int
    }

    /// `available` : hauteur de la zone de liste. `maxEvents` : au plus autant d'événements affichés (la
    /// spécification en garde 4 sur une carte pleine). Un titre de groupe n'est jamais affiché seul en bas de
    /// liste, sans au moins un de ses événements.
    static func fit(_ lines: [Line], available: CGFloat, spacing: CGFloat, maxEvents: Int) -> Result {
        var shown = 0
        var shownEvents = 0
        var used: CGFloat = 0
        for line in lines {
            if line.isEvent && shownEvents == maxEvents { break }
            let gap: CGFloat = shown == 0 ? 0 : spacing
            guard used + gap + line.height <= available + 0.5 else { break }
            used += gap + line.height
            shown += 1
            if line.isEvent { shownEvents += 1 }
        }
        while shown > 0, !lines[shown - 1].isEvent {
            shown -= 1
        }
        let totalEvents = lines.filter(\.isEvent).count
        return Result(shownLines: shown, hiddenEvents: totalEvents - lines[..<shown].filter(\.isEvent).count)
    }
}
