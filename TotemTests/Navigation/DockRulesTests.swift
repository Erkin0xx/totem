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
    }

    @Test func hideChoicesReadInSeconds() {
        #expect(DockRules.hideChoices.map(DockRules.hideChoiceLabel) == ["3 s", "5 s", "10 s", "20 s"])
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
    @Test func aNeighbourSlidesWithoutAJump() {
        #expect(PageMotion.plan(from: .home, to: .plan, reduceMotion: false) == .init(jump: nil, slides: true))
        #expect(PageMotion.plan(from: .weather, to: .recipes, reduceMotion: false) == .init(jump: nil, slides: true))
        #expect(PageMotion.duration == 0.35)
    }

    @Test func aFarPageJumpsToItsNeighbourOnTheStartSideThenSlidesOnePage() {
        // Accueil vers Météo : Recettes est posée sans animation, puis Météo arrive en glissant de la droite.
        #expect(PageMotion.plan(from: .home, to: .weather, reduceMotion: false) == .init(jump: .recipes, slides: true))
        // Quotidien vers Accueil : Plan est posée, puis l'accueil arrive de la gauche.
        #expect(PageMotion.plan(from: .life, to: .home, reduceMotion: false) == .init(jump: .plan, slides: true))
        #expect(PageMotion.plan(from: .home, to: .music, reduceMotion: false) == .init(jump: .plan, slides: true))
    }

    @Test func reduceMotionChangesThePageWithoutMovement() {
        #expect(PageMotion.plan(from: .home, to: .life, reduceMotion: true) == .init(jump: .life, slides: false))
        #expect(PageMotion.plan(from: .home, to: .plan, reduceMotion: true) == .init(jump: .plan, slides: false))
    }

    @Test func theSamePageDoesNothing() {
        #expect(PageMotion.plan(from: .sport, to: .sport, reduceMotion: false) == .init(jump: nil, slides: false))
    }

    @Test func theScrollEndsOnTheRequestedPage() {
        // Défaut corrigé : la page visée doit rester la page du routeur. Le plan finit toujours sur elle, soit
        // par le glissement, soit par le saut.
        for from in Page.allCases {
            for to in Page.allCases where to != from {
                for reduce in [false, true] {
                    let plan = PageMotion.plan(from: from, to: to, reduceMotion: reduce)
                    #expect(plan.slides || plan.jump == to)
                    if let jump = plan.jump, plan.slides {
                        #expect(PageMotion.distance(from: jump, to: to) == 1)
                    }
                }
            }
        }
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
        #expect(DockMetrics.handleTouchSize.height >= 60)
        #expect(DockMetrics.handleClearance == 40)
        #expect(DockMetrics.hiddenOffset > DockMetrics.height + DockMetrics.bottomGap)
    }
}

@MainActor
struct DockControllerTests {
    @Test func onlyAllowedRevealsAndVoiceOverBringsItBackAfterGoodNight() {
        let dock = DockController()
        #expect(!dock.isRevealed)
        dock.isAllowed = false
        dock.reveal()
        #expect(!dock.isRevealed)
        dock.isPinned = true
        #expect(!dock.isRevealed)
        dock.isAllowed = true
        #expect(dock.isRevealed)
        // Épinglé, un toucher sur la page ne le cache pas ; interdit, il se cache quand même.
        dock.hide()
        #expect(dock.isRevealed)
        dock.isAllowed = false
        #expect(!dock.isRevealed)
    }

    @Test func aTapOnThePageHidesAnUnpinnedDock() {
        let dock = DockController()
        dock.revealFromHandle()
        #expect(dock.isRevealed)
        dock.setTouching(true)
        dock.setTouching(false)
        #expect(dock.isRevealed)
        dock.hide()
        #expect(!dock.isRevealed)
    }
}
