import Foundation
import Testing
@testable import Totem

struct SemanticToneTests {
    @Test func aThirdColourSendsTheLeastSevereBackToNeutral() {
        // Énergie en baisse (vert), perturbation du métro (rouge) et bacs du jour (orange) affichés ensemble.
        let demanded: [SemanticTone] = [.positive, .danger, .alert]
        let allowed = ScreenColorBudget.allowed(demanded)
        #expect(allowed == [.danger, .alert])
        #expect(ScreenColorBudget.tone(.positive, allowed: allowed) == nil)
        #expect(ScreenColorBudget.tone(.danger, allowed: allowed) == .danger)
        #expect(ScreenColorBudget.tone(.alert, allowed: allowed) == .alert)
    }

    @Test func twoColoursOrLessAreAllKept() {
        #expect(ScreenColorBudget.allowed([.positive, .alert, .alert]) == [.positive, .alert])
        #expect(ScreenColorBudget.allowed([.positive]) == [.positive])
        #expect(ScreenColorBudget.allowed([]).isEmpty)
        // Sans budget (feuille des cartes repliées, autres écrans) : la couleur demandée.
        #expect(ScreenColorBudget.tone(.positive, allowed: nil) == .positive)
        #expect(ScreenColorBudget.tone(nil, allowed: [.positive]) == nil)
    }

    @Test func aFlatEnergyDeltaIsNeutral() {
        #expect(HomeTones.energy(percent: 0.2, isComparable: true) == nil)
        #expect(HomeTones.energy(percent: -0.4, isComparable: true) == nil)
        #expect(HomeTones.energy(percent: -11, isComparable: true) == .positive)
        #expect(HomeTones.energy(percent: 8, isComparable: true) == .alert)
        #expect(HomeTones.energy(percent: -11, isComparable: false) == nil)
        #expect(HomeTones.energy(percent: nil, isComparable: true) == nil)
    }

    @Test func otherHomeSources() {
        #expect(HomeTones.disruption(.important) == .danger)
        #expect(HomeTones.disruption(.normal) == .alert)
        #expect(HomeTones.disruption(nil) == nil)
        #expect(HomeTones.bins(isCollectionToday: true) == .alert)
        #expect(HomeTones.bins(isCollectionToday: false) == nil)
        #expect(HomeTones.bins(isCollectionToday: nil) == nil)
        #expect(HomeTones.lights(hasProblem: true) == .alert)
    }
}
