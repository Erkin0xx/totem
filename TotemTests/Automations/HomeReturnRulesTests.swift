import Foundation
import Testing
@testable import Totem

struct HomeReturnRulesTests {
    let last = iso("2026-12-07T15:00:00+01:00")

    func shouldReturn(after seconds: TimeInterval, minutes: Int = 5, activityCount: Int = 1, returnedFor: Int? = nil,
                      state: HomeReturnState = HomeReturnState(page: .weather)) -> Bool {
        HomeReturnRules.shouldReturn(now: last.addingTimeInterval(seconds), lastActivity: last, activityCount: activityCount,
                                     returnedFor: returnedFor, afterMinutes: minutes, state: state)
    }

    @Test func returnsAfterTheDelay() {
        #expect(!shouldReturn(after: 299))
        #expect(shouldReturn(after: 300))
        #expect(!shouldReturn(after: 599, minutes: 10))
        #expect(shouldReturn(after: 600, minutes: 10))
    }

    @Test func neverMeansNever() {
        #expect(!shouldReturn(after: 86_400, minutes: 0))
        #expect(!shouldReturn(after: 86_400, minutes: -1))
    }

    @Test func onceForEachIdlePeriod() {
        #expect(!shouldReturn(after: 3600, activityCount: 4, returnedFor: 4))
        // Une activité après le retour (toucher ou navigation par le code) ouvre une nouvelle période.
        #expect(shouldReturn(after: 3600, activityCount: 5, returnedFor: 4))
    }

    @Test func clockGoingBackDoesNotBlockTheNextReturn() {
        // Retour fait à 15:05 ; l'horloge recule d'une heure, puis un toucher à 14:10.
        let touch = iso("2026-12-07T14:10:00+01:00")
        #expect(HomeReturnRules.shouldReturn(now: touch.addingTimeInterval(300), lastActivity: touch, activityCount: 5,
                                             returnedFor: 4, afterMinutes: 5, state: HomeReturnState(page: .music)))
        #expect(!HomeReturnRules.shouldReturn(now: touch.addingTimeInterval(299), lastActivity: touch, activityCount: 5,
                                              returnedFor: 4, afterMinutes: 5, state: HomeReturnState(page: .music)))
    }

    @Test func alreadyHomeStillCountsToCloseSheets() {
        #expect(shouldReturn(after: 600, state: HomeReturnState()))
    }

    @Test func handOpenedScreensAndPagesGoBackHome() {
        let states: [HomeReturnState] = [
            HomeReturnState(page: .life, screen: .settings),
            HomeReturnState(page: .home, screen: .energy),
            HomeReturnState(page: .recipes, screen: .shopping),
            HomeReturnState(page: .plan),
            HomeReturnState(page: nil),
        ]
        for state in states {
            #expect(!HomeReturnRules.isExempt(state))
            #expect(shouldReturn(after: 600, state: state))
        }
    }

    @Test func exceptions() {
        let states: [HomeReturnState] = [
            HomeReturnState(page: .recipes),
            HomeReturnState(page: .recipes, screen: .cooking(UUID())),
            HomeReturnState(page: .weather, isTimerRinging: true),
            HomeReturnState(screen: .goodNight),
            HomeReturnState(page: .home, isGoodNightMode: true),
            HomeReturnState(screen: .guest),
            HomeReturnState(page: .home, isGuestMode: true),
            HomeReturnState(screen: .fireplace),
        ]
        for state in states {
            #expect(HomeReturnRules.isExempt(state))
            #expect(!shouldReturn(after: 86_400, state: state))
        }
    }

    @Test func settingsOverRecipesStillGoHome() {
        #expect(!HomeReturnRules.isExempt(HomeReturnState(page: .recipes, screen: .settings)))
    }

    // MARK: Feuilles et QR ouverts par-dessus

    @Test func overlayOnAPageClosesWhenAnyScreenCoversIt() {
        #expect(!HomeReturnRules.closesOverlay(origin: nil, screen: nil, isBlackout: false))
        for screen: Screen in [.settings, .goodNight, .guest, .energy, .shopping, .fireplace, .wakeAlarms, .cooking(UUID())] {
            #expect(HomeReturnRules.closesOverlay(origin: nil, screen: screen, isBlackout: false))
        }
    }

    @Test func qrOpenedFromSettingsClosesWhenGoodNightOrGuestReplacesThem() {
        // Depuis les Réglages, l'écran ne repasse jamais par nil : Bonne nuit ou Invité le remplacent directement.
        #expect(!HomeReturnRules.closesOverlay(origin: .settings, screen: .settings, isBlackout: false))
        #expect(HomeReturnRules.closesOverlay(origin: .settings, screen: .goodNight, isBlackout: false))
        #expect(HomeReturnRules.closesOverlay(origin: .settings, screen: .guest, isBlackout: false))
        #expect(HomeReturnRules.closesOverlay(origin: .settings, screen: .fireplace, isBlackout: false))
        #expect(HomeReturnRules.closesOverlay(origin: .settings, screen: nil, isBlackout: false))
    }

    @Test func overlayClosesWhenTheAbsenceVeilComesOn() {
        #expect(HomeReturnRules.closesOverlay(origin: nil, screen: nil, isBlackout: true))
        #expect(HomeReturnRules.closesOverlay(origin: .settings, screen: .settings, isBlackout: true))
    }

    @Test func cookingStepsAreDistinctScreens() {
        let recipe = UUID()
        #expect(!HomeReturnRules.closesOverlay(origin: .cooking(recipe), screen: .cooking(recipe), isBlackout: false))
        #expect(HomeReturnRules.closesOverlay(origin: .cooking(recipe), screen: .cooking(UUID()), isBlackout: false))
    }

    @MainActor
    @Test func guestReplacingSettingsNeverLeavesSettingsBehind() {
        // Réglages ouverts, QR par-dessus, puis Invité activé à distance : les Réglages sont remplacés, et la fin
        // d'Invité rend la page, jamais les Réglages d'Erki.
        let router = AppRouter(now: iso("2026-12-07T21:00:00+01:00"))
        #expect(router.present(.settings))
        #expect(router.present(.guest))
        #expect(HomeReturnRules.closesOverlay(origin: .settings, screen: router.screen, isBlackout: router.isBlackout))
        #expect(!router.present(.settings))
        router.dismiss(.guest)
        #expect(router.screen == nil)
    }
}
