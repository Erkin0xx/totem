import CoreGraphics

/// Carte Musique de l'accueil : ce qu'elle propose au repos et la taille de sa pochette.
enum HomeMusicRules {
    /// Au repos (rien dans la file de Musique) : lancer la première playlist favorite, sinon ouvrir la page Musique.
    enum Idle: Equatable, Sendable {
        case playlist(Playlist)
        case openMusic
    }

    static func idle(playlists: [Playlist], favoriteIds: [String], authorization: MusicAuthorization) -> Idle {
        guard authorization == .authorized,
              let first = FavoritePlaylists.displayed(playlists, favoriteIds: favoriteIds).first else { return .openMusic }
        return .playlist(first)
    }

    /// Pochette en ligne, à côté du titre, tant que la carte est basse.
    static let inlineArtworkSide: CGFloat = 76
    /// En dessous de ce côté, une pochette au-dessus du titre ne vaut pas mieux que la pochette en ligne : elle y reste.
    static let stackedArtworkMinimum: CGFloat = 88

    /// Côté de la pochette posée au-dessus du titre, dans une zone de `width` x `height` dont `textHeight` revient au
    /// titre et à l'artiste ; nil si elle reste en ligne, à côté du titre.
    static func stackedArtworkSide(width: CGFloat, height: CGFloat, textHeight: CGFloat,
                                   spacing: CGFloat) -> CGFloat? {
        let side = min(width, height - textHeight - spacing).rounded(.down)
        return side >= stackedArtworkMinimum ? side : nil
    }
}
