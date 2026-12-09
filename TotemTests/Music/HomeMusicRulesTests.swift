import CoreGraphics
import Testing
@testable import Totem

struct HomeMusicRulesTests {
    let library = [
        Playlist(id: "a", name: "Dimanche matin"),
        Playlist(id: "b", name: "Jazz du soir"),
    ]

    @Test func atRestTheCardOffersTheFirstFavoritePlaylist() {
        #expect(HomeMusicRules.idle(playlists: library, favoriteIds: ["b", "a"], authorization: .authorized)
                == .playlist(library[1]))
        // Sans favorite : la première de la bibliothèque, comme les affiches de la page Musique.
        #expect(HomeMusicRules.idle(playlists: library, favoriteIds: [], authorization: .authorized)
                == .playlist(library[0]))
    }

    @Test func withoutPlaylistOrAccessTheCardOpensTheMusicPage() {
        #expect(HomeMusicRules.idle(playlists: [], favoriteIds: [], authorization: .authorized) == .openMusic)
        #expect(HomeMusicRules.idle(playlists: library, favoriteIds: ["a"], authorization: .denied) == .openMusic)
        #expect(HomeMusicRules.idle(playlists: library, favoriteIds: ["a"], authorization: .notDetermined)
                == .openMusic)
    }

    @Test func theArtworkGoesAboveTheTitleOnlyWhenItCanBeLarge() {
        // Carte basse (format Journée, rangée 1) : zone de 92 pt, la pochette reste en ligne.
        #expect(HomeMusicRules.stackedArtworkSide(width: 244, height: 92, textHeight: 52, spacing: 12) == nil)
        // À côté de la bande sur l'iPad d'Erki : zone de 152 pt, pochette de 88 au-dessus du titre.
        #expect(HomeMusicRules.stackedArtworkSide(width: 244, height: 152, textHeight: 52, spacing: 12) == 88)
        // Carte haute à côté de la bande : la pochette prend la hauteur restante, au plus la largeur.
        #expect(HomeMusicRules.stackedArtworkSide(width: 244, height: 240, textHeight: 52, spacing: 12) == 176)
        #expect(HomeMusicRules.stackedArtworkSide(width: 244, height: 500, textHeight: 52, spacing: 12) == 244)
        let threshold = HomeMusicRules.stackedArtworkMinimum + 52 + 12
        #expect(HomeMusicRules.stackedArtworkSide(width: 244, height: threshold, textHeight: 52, spacing: 12)
                == HomeMusicRules.stackedArtworkMinimum)
        #expect(HomeMusicRules.stackedArtworkSide(width: 244, height: threshold - 1, textHeight: 52, spacing: 12)
                == nil)
    }
}
