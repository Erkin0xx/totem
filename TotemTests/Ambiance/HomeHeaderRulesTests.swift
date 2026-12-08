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

    @Test func airAndPollenShareOnePillColouredByTheWorse() {
        #expect(HomeHeaderRules.airAlert(air: nil, pollen: nil) == nil)
        let both = HomeHeaderRules.airAlert(air: .fair, pollen: birchHigh)
        #expect(both == HomeAirAlert(air: .fair, pollen: birchHigh, level: .danger))
        #expect(HomeHeaderRules.airAlert(air: .poor, pollen: birchModerate)?.level == .danger)
        #expect(HomeHeaderRules.airAlert(air: .moderate, pollen: birchModerate)?.level == .alert)
        let pollenOnly = HomeHeaderRules.airAlert(air: nil, pollen: birchModerate)
        #expect(pollenOnly == HomeAirAlert(air: nil, pollen: birchModerate, level: .alert))
        #expect(HomeHeaderRules.airAlert(air: .veryPoor, pollen: nil)?.level == .danger)
    }
}
