import Foundation
import Testing
@testable import Totem

struct DockRulesTests {
    let shownAt = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func theDockHidesAfterTheDelayButNeverUnderTheFinger() {
        let delay = DockRules.hideDelay(seconds: 5)
        #expect(!DockRules.shouldHide(now: shownAt.addingTimeInterval(4.9), lastActivity: shownAt, delay: delay,
                                      isTouching: false, isPinned: false))
        #expect(DockRules.shouldHide(now: shownAt.addingTimeInterval(5), lastActivity: shownAt, delay: delay,
                                     isTouching: false, isPinned: false))
        #expect(!DockRules.shouldHide(now: shownAt.addingTimeInterval(60), lastActivity: shownAt, delay: delay,
                                      isTouching: true, isPinned: false))
        #expect(!DockRules.shouldHide(now: shownAt.addingTimeInterval(60), lastActivity: shownAt, delay: delay,
                                      isTouching: false, isPinned: true))
    }

    @Test func anOpenMenuHoldsTheDockLongerThanTheDelay() {
        let hold = shownAt.addingTimeInterval(DockRules.menuHoldSeconds)
        #expect(DockRules.hideDate(lastActivity: shownAt, delay: 3, holdUntil: hold) == hold)
        #expect(DockRules.hideDate(lastActivity: shownAt, delay: 20, holdUntil: hold) == shownAt.addingTimeInterval(20))
        #expect(!DockRules.shouldHide(now: shownAt.addingTimeInterval(5), lastActivity: shownAt, delay: 3,
                                      holdUntil: hold, isTouching: false, isPinned: false))
    }

    @Test func theDelayHasAFloorAndADefault() {
        #expect(DockRules.hideDelay(seconds: 10) == 10)
        #expect(DockRules.hideDelay(seconds: 1) == 2)
        #expect(DockRules.hideDelay(seconds: 0) == 5)
        #expect(DockRules.hideDelay(seconds: -3) == 5)
        #expect(DockRules.hideChoices.contains(DockRules.defaultHideSeconds))
        #expect(DockRules.hideChoices.allSatisfy { $0 >= DockRules.minimumHideSeconds })
    }

    @Test func guestAndGoodNightKeepTheDockAway() {
        #expect(DockRules.isAllowed(isGuestActive: false, isGoodNightActive: false))
        #expect(!DockRules.isAllowed(isGuestActive: true, isGoodNightActive: false))
        #expect(!DockRules.isAllowed(isGuestActive: false, isGoodNightActive: true))
        #expect(!DockRules.revealsOnPageChange(isAutomatic: false, isAllowed: false))
    }

    @Test func aPageChangeShowsTheDockExceptTheAutomaticReturnHome() {
        // Un changement de page fait par quelqu'un (doigt, dock, mode) note une activité à l'instant même ; le
        // retour automatique à l'accueil arrive des minutes après la dernière.
        #expect(!DockRules.isAutomaticPageChange(lastActivity: shownAt, now: shownAt))
        #expect(!DockRules.isAutomaticPageChange(lastActivity: shownAt, now: shownAt.addingTimeInterval(0.2)))
        #expect(DockRules.isAutomaticPageChange(lastActivity: shownAt, now: shownAt.addingTimeInterval(300)))
        #expect(DockRules.revealsOnPageChange(isAutomatic: false, isAllowed: true))
        #expect(!DockRules.revealsOnPageChange(isAutomatic: true, isAllowed: true))
    }

    @Test func screensSettingsDecodeTheDockDelayTolerantly() throws {
        let empty = try JSONCoding.decoder.decode(ScreensSettings.self, from: Data("{}".utf8))
        #expect(empty.dockHideAfterSeconds == DockRules.defaultHideSeconds)
        let set = try JSONCoding.decoder.decode(ScreensSettings.self, from: Data(#"{"dockHideAfterSeconds": 10}"#.utf8))
        #expect(set.dockHideAfterSeconds == 10)
        let broken = Data(#"{"dockHideAfterSeconds": "vite"}"#.utf8)
        #expect(try JSONCoding.decoder.decode(ScreensSettings.self, from: broken).dockHideAfterSeconds == 5)
    }
}

struct PageMotionTests {
    @Test func aNeighbourSlidesInAboutAThirdOfASecond() {
        #expect(PageMotion.style(from: .home, to: .plan, reduceMotion: false) == .slide(duration: 0.35))
        #expect(PageMotion.duration(distance: 1) == PageMotion.baseDuration)
    }

    @Test func aFarPageTakesALittleLongerWithinACap() {
        let far = PageMotion.duration(distance: PageMotion.distance(from: .home, to: .life))
        #expect(far > PageMotion.baseDuration)
        #expect(far <= PageMotion.maximumDuration)
        #expect(PageMotion.duration(distance: 100) == PageMotion.maximumDuration)
        #expect(PageMotion.distance(from: .life, to: .home) == Page.allCases.count - 1)
    }

    @Test func reduceMotionChangesThePageWithoutMovement() {
        #expect(PageMotion.style(from: .home, to: .life, reduceMotion: true) == .immediate)
    }

    @Test func onlyThePagesInBetweenAreSkipped() {
        let skipped = Page.allCases.filter { PageMotion.isSkipped($0, from: .home, to: .weather) }
        #expect(skipped == [.plan, .music, .recipes])
        let backwards = Page.allCases.filter { PageMotion.isSkipped($0, from: .trips, to: .music) }
        #expect(backwards == [.recipes, .weather, .sport])
        #expect(Page.allCases.filter { PageMotion.isSkipped($0, from: .home, to: .plan) }.isEmpty)
    }
}

struct DockMetricsTests {
    @Test func theDockFitsTheScreenWithSixtyPointTargets() {
        let width = DockMetrics.width(buttons: Page.allCases.count + 3)
        #expect(width <= 1024 - 2 * 20)
        #expect(DockMetrics.slotWidth >= 60 && DockMetrics.height >= 60)
        // Rond des bouts concentrique à la capsule : même écart en haut et sur le côté.
        #expect(DockMetrics.horizontalPadding + (DockMetrics.slotWidth - DockMetrics.buttonDiameter) / 2
                == DockMetrics.verticalPadding)
    }

    @Test func theHandleStaysInTheBottomMarginAndTheHiddenDockOffScreen() {
        #expect(DockMetrics.handleBottom + DockMetrics.handleSize.height <= 20)
        #expect(DockMetrics.handleTouchSize.height >= 44)
        #expect(DockMetrics.hiddenOffset > DockMetrics.height + DockMetrics.bottomGap)
    }
}
