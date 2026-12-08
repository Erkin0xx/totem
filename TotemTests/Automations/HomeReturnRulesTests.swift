import Foundation
import Testing
@testable import Totem

struct HomeReturnRulesTests {
    let last = iso("2026-12-07T15:00:00+01:00")

    func shouldReturn(after seconds: TimeInterval, minutes: Int = 5, lastReturn: Date? = nil,
                      state: HomeReturnState = HomeReturnState(page: .weather)) -> Bool {
        HomeReturnRules.shouldReturn(now: last.addingTimeInterval(seconds), lastInteraction: last,
                                     lastReturn: lastReturn, afterMinutes: minutes, state: state)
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
        let returned = last.addingTimeInterval(300)
        #expect(!shouldReturn(after: 3600, lastReturn: returned))
        // Une interaction après le retour ouvre une nouvelle période.
        #expect(HomeReturnRules.shouldReturn(now: returned.addingTimeInterval(600), lastInteraction: returned.addingTimeInterval(1),
                                             lastReturn: returned, afterMinutes: 5, state: HomeReturnState(page: .music)))
        #expect(shouldReturn(after: 3600, lastReturn: last.addingTimeInterval(-60)))
    }

    @Test func alreadyHomeStillCountsToCloseSheets() {
        #expect(shouldReturn(after: 600, state: HomeReturnState()))
    }

    @Test func handOpenedScreensAndPagesGoBackHome() {
        let states: [HomeReturnState] = [
            HomeReturnState(page: .life, screen: .settings),
            HomeReturnState(page: .home, screen: .energy),
            HomeReturnState(page: .home, screen: .wifiQR),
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
}
