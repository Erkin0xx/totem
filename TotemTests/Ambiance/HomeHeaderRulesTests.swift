import Foundation
import Testing
@testable import Totem

struct HomeHeaderRulesTests {
    private let birchModerate = PollenLevel(kind: .birch, value: 30)
    private let birchHigh = PollenLevel(kind: .birch, value: 120)

    @Test func neverMoreThanFourPillsEvenWhenEverythingIsShown() {
        let alert = HomeHeaderRules.airAlert(air: .fair, pollen: birchModerate)
        let rains: [RainOutlook?] = [nil, .ongoing, .startsAt(Date(timeIntervalSince1970: 0))]
        for rain in rains {
            for air in [nil, alert] {
                for folded in [0, 1, 5] {
                    let pills = HomeHeaderRules.pills(rain: rain, air: air, foldedCount: folded)
                    #expect(pills.count <= HomeHeaderRules.maxPills)
                    #expect(pills.first == .weather)
                    #expect(pills.contains(.folded(folded)) == (folded > 0))
                }
            }
        }
        let full = HomeHeaderRules.pills(rain: .ongoing, air: alert, foldedCount: 2)
        #expect(full == [.weather, .rain(.ongoing), .air(alert!), .folded(2)])
    }

    @Test func airAndPollenShareOnePillWithASingleColour() {
        #expect(HomeHeaderRules.airAlert(air: nil, pollen: nil) == nil)
        // Pollen fort, air moyen : le pollen est rouge, l'air reste neutre (pas rouge à cause du pollen).
        let both = HomeHeaderRules.airAlert(air: .fair, pollen: birchHigh)
        #expect(both == HomeAirAlert(air: .fair, pollen: birchHigh, level: .danger, airTone: nil, pollenTone: .danger))
        let poorAir = HomeHeaderRules.airAlert(air: .poor, pollen: birchModerate)
        #expect(poorAir?.level == .danger)
        #expect(poorAir?.airTone == .danger)
        #expect(poorAir?.pollenTone == nil)
        // Même niveau : les deux pictos gardent leur couleur, qui est la même.
        let same = HomeHeaderRules.airAlert(air: .moderate, pollen: birchModerate)
        #expect(same?.airTone == .alert && same?.pollenTone == .alert)
        let pollenOnly = HomeHeaderRules.airAlert(air: nil, pollen: birchModerate)
        #expect(pollenOnly == HomeAirAlert(air: nil, pollen: birchModerate, level: .alert, airTone: nil,
                                           pollenTone: .alert))
        #expect(HomeHeaderRules.airAlert(air: .veryPoor, pollen: nil)?.level == .danger)
    }
}
