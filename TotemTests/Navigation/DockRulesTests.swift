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

struct DockSwipeRulesTests {
    let screen = CGSize(width: 1024, height: 768)

    @Test func theSwipeStartsInTheBottomMarginAcrossTheWholeWidth() {
        #expect(DockSwipeRules.startsInZone(CGPoint(x: 4, y: 767), in: screen))
        #expect(DockSwipeRules.startsInZone(CGPoint(x: 1020, y: 750), in: screen))
        #expect(DockSwipeRules.startsInZone(CGPoint(x: 512, y: 748), in: screen))
        // La bande est la marge des pages : aucune carte n'y descend.
        #expect(DockSwipeRules.edgeBand <= Theme.base.space.pageMargin)
    }

    @Test func theSwipeAlsoStartsOnTheHandleButNotOnACardAboveTheEdge() {
        // Zone tactile de la poignée : 200 x 60, centrée en bas.
        #expect(DockSwipeRules.startsInZone(CGPoint(x: 512, y: 712), in: screen))
        #expect(DockSwipeRules.startsInZone(CGPoint(x: 600, y: 730), in: screen))
        // Au-dessus de la bande, hors de la poignée : une carte, le glissement ne commence pas.
        #expect(!DockSwipeRules.startsInZone(CGPoint(x: 200, y: 740), in: screen))
        #expect(!DockSwipeRules.startsInZone(CGPoint(x: 900, y: 700), in: screen))
        #expect(!DockSwipeRules.startsInZone(CGPoint(x: 512, y: 700), in: screen))
        #expect(!DockSwipeRules.startsInZone(CGPoint(x: 512, y: 300), in: screen))
        #expect(!DockSwipeRules.startsInZone(CGPoint(x: 512, y: 767), in: .zero))
    }

    @Test func onlyAnUpwardMostlyVerticalMoveBegins() {
        #expect(DockSwipeRules.begins(translation: CGSize(width: 0, height: -12)))
        #expect(DockSwipeRules.begins(translation: CGSize(width: 6, height: -10)))
        // Balayage de page, même un peu montant : il reste aux pages.
        #expect(!DockSwipeRules.begins(translation: CGSize(width: -14, height: -6)))
        #expect(!DockSwipeRules.begins(translation: CGSize(width: 10, height: -10)))
        #expect(!DockSwipeRules.begins(translation: CGSize(width: 0, height: 12)))
    }

    @Test func theDockFollowsTheFingerOverItsTravel() {
        let travel = DockSwipeRules.travel
        #expect(travel == DockMetrics.hiddenOffset)
        #expect(DockSwipeRules.progress(translationY: 0) == 0)
        #expect(DockSwipeRules.progress(translationY: -travel / 2) == 0.5)
        #expect(DockSwipeRules.progress(translationY: -travel * 3) == 1)
        #expect(DockSwipeRules.progress(translationY: 30) == 0)
        #expect(DockSwipeRules.progress(translationY: .nan) == 0)
    }

    @Test func theDockOpensWhenRaisedFarEnoughOrFlicked() {
        let threshold = DockSwipeRules.travel * DockSwipeRules.openProgress
        #expect(DockSwipeRules.shouldOpen(translationY: -threshold - 0.5, velocityY: 0))
        #expect(!DockSwipeRules.shouldOpen(translationY: -threshold + 2, velocityY: 0))
        // Coup de pouce vers le haut : il ouvre même sur une courte course.
        #expect(DockSwipeRules.shouldOpen(translationY: -12, velocityY: -800))
        // Relancé vers le bas : il redescend, même monté haut.
        #expect(!DockSwipeRules.shouldOpen(translationY: -90, velocityY: 700))
        #expect(!DockSwipeRules.shouldOpen(translationY: 10, velocityY: -800))
    }
}

@MainActor
struct DockSwipeControllerTests {
    @Test func aSwipeFollowsThenOpensOrFallsBack() {
        let dock = DockController()
        dock.swipeMoved(progress: 0.3)
        #expect(dock.swipeProgress == 0.3)
        dock.swipeEnded(opens: false)
        #expect(dock.swipeProgress == nil)
        #expect(!dock.isRevealed)
        dock.swipeMoved(progress: 0.6)
        dock.swipeEnded(opens: true)
        #expect(dock.swipeProgress == nil)
        #expect(dock.isRevealed)
        // Déjà montré : un nouveau glissement ne le fait pas suivre.
        #expect(!dock.acceptsSwipe)
        dock.swipeMoved(progress: 0.5)
        #expect(dock.swipeProgress == nil)
    }

    @Test func guestAndGoodNightRefuseTheSwipe() {
        let dock = DockController()
        dock.swipeMoved(progress: 0.4)
        dock.isAllowed = false
        #expect(dock.swipeProgress == nil)
        #expect(!dock.acceptsSwipe)
        dock.swipeMoved(progress: 0.8)
        dock.swipeEnded(opens: true)
        #expect(!dock.isRevealed)
    }
}
