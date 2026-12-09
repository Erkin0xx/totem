import Foundation
import Testing
@testable import Totem

struct AirPlayNamesTests {
    @Test func raopNamesDropTheHardwareAddress() {
        #expect(AirPlayNames.displayName("A1B2C3D4E5F6@MacBook d'Erki") == "MacBook d'Erki")
        #expect(AirPlayNames.displayName("a1b2c3d4e5f6@Salon") == "Salon")
        #expect(AirPlayNames.displayName("MacBook d'Erki") == "MacBook d'Erki")
    }

    @Test func anAtSignInsideARealNameIsKept() {
        #expect(AirPlayNames.displayName("Erki@Maison") == "Erki@Maison")
        #expect(AirPlayNames.displayName("@Salon") == "@Salon")
    }

    @Test func matchingIgnoresCaseAccentsAndPrefix() {
        #expect(AirPlayNames.matches("A1B2C3D4E5F6@Mac Studio Élodie", receiverName: "mac studio elodie"))
        #expect(AirPlayNames.matches("Mac Studio Élodie", receiverName: "  MAC STUDIO ÉLODIE "))
        #expect(!AirPlayNames.matches("A1B2C3D4E5F6@Mac Studio", receiverName: "Mac Studio Élodie"))
    }

    @Test func typographicApostrophesMatchTheStraightOne() {
        #expect(AirPlayNames.matches("A1B2C3D4E5F6@MacBook d\u{2019}Erki", receiverName: "MacBook d'Erki"))
        #expect(AirPlayNames.matches("MacBook d'Erki", receiverName: "macbook d\u{2019}erki"))
        #expect(AirPlayNames.receivers(from: ["MacBook d\u{2019}Erki", "A1B2C3D4E5F6@MacBook d'Erki"]).count == 1)
    }

    @Test func emptyReceiverNameNeverMatches() {
        #expect(!AirPlayNames.matches("Salon", receiverName: ""))
        #expect(!AirPlayNames.isVisible("   ", among: ["Salon", "A1B2C3D4E5F6@Salon"]))
    }

    @Test func receiversAreUniqueAndSorted() {
        let names = ["A1B2C3D4E5F6@MacBook d'Erki", "Salon (Apple TV)", "MacBook d'Erki", "5C3E7A0B1D2F@HomePod"]
        #expect(AirPlayNames.receivers(from: names) == ["HomePod", "MacBook d'Erki", "Salon (Apple TV)"])
        #expect(AirPlayNames.isVisible("macbook d'erki", among: names))
    }
}

struct VolumeRulesTests {
    @Test func voiceOverStepsByFivePercentOnTheGrid() {
        #expect(VolumeRules.stepped(0.42, up: true) == 9.0 / 20)
        #expect(VolumeRules.stepped(0.42, up: false) == 8.0 / 20)
        #expect(VolumeRules.stepped(0.5, up: true) == 11.0 / 20)
        #expect(VolumeRules.stepped(0.5, up: false) == 9.0 / 20)
        #expect(VolumeRules.percent(VolumeRules.stepped(0.45, up: true)) == 50)
    }

    @Test func voiceOverStepsStopAtTheBounds() {
        #expect(VolumeRules.stepped(1, up: true) == 1)
        #expect(VolumeRules.stepped(0.99, up: true) == 1)
        #expect(VolumeRules.stepped(0, up: false) == 0)
        #expect(VolumeRules.stepped(0.01, up: false) == 0)
        #expect(VolumeRules.stepped(-3, up: false) == 0)
        #expect(VolumeRules.stepped(.nan, up: true) == 1.0 / 20)
    }

    @Test func percentIsRoundedAndClamped() {
        #expect(VolumeRules.percent(0.42) == 42)
        #expect(VolumeRules.percent(0.4375) == 44)
        #expect(VolumeRules.percent(1.4) == 100)
    }

    @Test func throttleLetsOneSendPerInterval() {
        var gate = ThrottleGate(interval: 0.1)
        let start = iso("2026-12-07T20:00:00+01:00")
        let sent = [0, 0.05, 0.1].map { gate.shouldSend(at: start.addingTimeInterval($0)) }
        #expect(sent == [true, false, true])
        gate.reset()
        let afterReset = gate.shouldSend(at: start.addingTimeInterval(0.11))
        #expect(afterReset)
    }
}

struct FavoritePlaylistsTests {
    let all = [
        Playlist(id: "a", name: "Dimanche matin"),
        Playlist(id: "b", name: "Jazz du soir"),
        Playlist(id: "c", name: "En cuisine"),
        Playlist(id: "d", name: "Apéro"),
    ]

    @Test func favoritesFollowTheChosenOrder() {
        let ordered = FavoritePlaylists.ordered(all, favoriteIds: ["c", "gone", "a", "c"])
        #expect(ordered.map(\.id) == ["c", "a"])
    }

    @Test func withoutFavoritesTheWholeLibraryIsShown() {
        #expect(FavoritePlaylists.displayed(all, favoriteIds: []).map(\.id) == ["a", "b", "c", "d"])
        #expect(FavoritePlaylists.displayed(all, favoriteIds: ["gone"]).map(\.id) == ["a", "b", "c", "d"])
        #expect(FavoritePlaylists.displayed(all, favoriteIds: ["d", "b"]).map(\.id) == ["d", "b"])
    }

    @Test func toggleAddsAtTheEndAndRemoves() {
        #expect(FavoritePlaylists.toggled(["a"], id: "c") == ["a", "c"])
        #expect(FavoritePlaylists.toggled(["a", "c"], id: "a") == ["c"])
    }

    @Test func moveKeepsFavoritesMissingFromTheLibrary() {
        let favorites = ["a", "gone", "b", "c"]
        let visible = ["a", "b", "c"]
        #expect(FavoritePlaylists.moved(favorites, visibleIds: visible, from: [2], to: 0) == ["c", "a", "b", "gone"])
        #expect(FavoritePlaylists.moved(favorites, visibleIds: visible, from: [0], to: 3) == ["b", "c", "a", "gone"])
        #expect(FavoritePlaylists.moved(favorites, visibleIds: visible, from: [0, 1], to: 3) == ["c", "a", "b", "gone"])
    }

    @Test func fallbackArtworkColorsAreStable() {
        let first = ArtworkPalette.colors(for: "Jazz du soir")
        let second = ArtworkPalette.colors(for: "Jazz du soir")
        #expect(first.top == second.top)
        #expect(ArtworkPalette.colors(for: "x", preferredHex: "#3B6FD9").top.hex == "#3B6FD9")
    }
}

struct SliderTrackingTests {
    @Test func theFingerMovesTheValueByWhatItTravelsWithoutJumping() {
        // 50 pt sur une piste de 200 : un quart, quel que soit l'endroit touché.
        #expect(near(SliderTracking.value(0.4, moved: 50, trackWidth: 200), 0.65))
        #expect(near(SliderTracking.value(0.4, moved: -50, trackWidth: 200), 0.15))
        #expect(SliderTracking.value(0.4, moved: 0, trackWidth: 200) == 0.4)
    }

    @Test func theValueStopsAtTheEndsAndRespondsAtOnceOnTheWayBack() {
        var value = 0.9
        for delta: CGFloat in [40, 40, 40] {
            value = SliderTracking.value(value, moved: delta, trackWidth: 200)
        }
        #expect(value == 1)
        // Revenu de la butée, le premier pas en arrière agit tout de suite.
        #expect(near(SliderTracking.value(value, moved: -20, trackWidth: 200), 0.9))
        #expect(SliderTracking.value(0.05, moved: -100, trackWidth: 200) == 0)
    }

    @Test func aMissingTrackOrBrokenInputKeepsAValidValue() {
        #expect(SliderTracking.value(0.3, moved: 50, trackWidth: 0) == 0.3)
        #expect(SliderTracking.value(0.3, moved: .nan, trackWidth: 200) == 0.3)
        #expect(near(SliderTracking.value(.nan, moved: 10, trackWidth: 200), 0.05))
        #expect(SliderTracking.value(1.7, moved: 0, trackWidth: 200) == 1)
    }

    @Test func aDragStartsAtZeroStepsByDeltaAndCommitsOnlyWhatChanged() {
        var drag = SliderDrag()
        // Premier mouvement : translation comptée depuis zéro, pas de saut.
        let first = drag.move(value: 0.4, translation: 20, trackWidth: 200)
        #expect(near(first ?? -1, 0.5))
        let second = drag.move(value: first ?? 0, translation: 60, trackWidth: 200)
        #expect(near(second ?? -1, 0.7))
        #expect(drag.isActive && drag.hasChanged)
        #expect(drag.finish(value: 0.7) == 0.7)
        #expect(drag == SliderDrag())
    }

    @Test func aTapWithoutMovementSendsNothing() {
        var drag = SliderDrag()
        #expect(drag.move(value: 0.4, translation: 0, trackWidth: 200) == nil)
        #expect(drag.finish(value: 0.4) == nil)
        // Rien de commencé : rien à envoyer.
        #expect(drag.finish(value: 0.4) == nil)
        // En butée, pousser plus loin ne change rien.
        #expect(drag.move(value: 1, translation: 40, trackWidth: 200) == nil)
        #expect(drag.finish(value: 1) == nil)
    }

    @Test func aCancelledDragDoesNotLeakItsTranslationIntoTheNextOne() {
        var drag = SliderDrag()
        _ = drag.move(value: 0.2, translation: 120, trackWidth: 200)
        // Geste annulé (écran présenté, bouton d'accueil) : même chemin que la fin, la valeur atteinte est envoyée.
        #expect(near(drag.finish(value: 0.8) ?? -1, 0.8))
        // Le geste suivant repart de zéro : 10 pt font 5 %, pas -120 + 10.
        #expect(near(drag.move(value: 0.8, translation: 10, trackWidth: 200) ?? -1, 0.85))
    }

    private func near(_ a: Double, _ b: Double) -> Bool {
        abs(a - b) < 1e-9
    }
}
