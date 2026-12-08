import Foundation
import Testing
@testable import Totem

/// Règles des écrans plein écran du lot D6 : Courses, Énergie, Placer les lampes, Bonne nuit.
@MainActor
struct ShoppingScreenRoutingTests {
    @Test func shoppingIsAHandOpenedScreen() {
        let router = AppRouter()
        router.show(.recipes)
        #expect(router.present(.shopping))
        #expect(router.screen == .shopping)
        #expect(Screen.shopping.priority == Screen.energy.priority)
        // Bonne nuit et Invité passent devant ; les Réglages le remplacent.
        #expect(router.present(.goodNight))
        #expect(!router.present(.shopping))
    }

    @Test func homeReturnAndBlackoutCloseIt() {
        let router = AppRouter()
        router.show(.recipes)
        router.present(.shopping)
        #expect(router.returnHome())
        #expect(router.screen == nil)
        #expect(router.page == .home)
        router.present(.shopping)
        router.isBlackout = true
        #expect(router.screen == nil)
    }

    @Test func homeReturnIsNotBlockedByTheRecipesPageBehindIt() {
        let state = HomeReturnState(page: .recipes, screen: .shopping)
        #expect(!HomeReturnRules.isExempt(state))
        #expect(HomeReturnRules.isExempt(HomeReturnState(page: .recipes)))
    }
}

struct ShoppingListSummaryTests {
    func item(_ label: String, checked: Bool = false, author: String? = nil) -> ShoppingItem {
        ShoppingItem(id: UUID(), label: label, quantity: nil, recipeId: nil, checked: checked,
                     createdAt: iso("2026-12-08T10:00:00+01:00"), author: author)
    }

    @Test func counts() {
        let items = [item("Pain"), item("Lait", checked: true), item("Beurre")]
        #expect(ShoppingListSummary.remainingCount(items) == 2)
        #expect(ShoppingListSummary.remainingText(items) == "2 à acheter")
        #expect(ShoppingListSummary.checkedText(items) == "1 coché")
        #expect(ShoppingListSummary.checkedText(items.map { var copy = $0; copy.checked = true; return copy }) == "3 cochés")
    }

    @Test func emptyOrAllChecked() {
        #expect(ShoppingListSummary.remainingText([]) == "Rien à acheter")
        #expect(ShoppingListSummary.checkedText([]) == nil)
        #expect(ShoppingListSummary.remainingText([item("Lait", checked: true)]) == "Rien à acheter")
    }

    @Test func tagsGiveTheRecipeThenTheAuthor() {
        #expect(ShoppingListSummary.tags(item("Parmesan", author: "Léa"), recipeTitle: "Risotto") == ["Risotto", "par Léa"])
        #expect(ShoppingListSummary.tags(item("Pain", author: "  "), recipeTitle: " ").isEmpty)
        #expect(ShoppingListSummary.tags(item("Pain"), recipeTitle: nil).isEmpty)
    }
}

struct EnergyScreenRulesTests {
    let day = iso("2026-12-07T00:00:00+01:00")
    let reference = iso("2026-11-30T00:00:00+01:00")

    func energyDay(_ date: Date, kWh: Double, missing: Int = 0) -> EnergyDay {
        EnergyDay(date: date, points: [], totalKWh: kWh, maxPowerW: nil, maxPowerAt: nil, missingSlots: missing)
    }

    func summary(_ kWh: Double, reference referenceKWh: Double?, missing: Int = 0) -> EnergySummary {
        EnergySummary(day: energyDay(day, kWh: kWh, missing: missing),
                      reference: referenceKWh.map { energyDay(reference, kWh: $0) }, pricePerKWh: 0.2)
    }

    @Test func trendFollowsTheGap() {
        #expect(EnergyTrend.of(summary(9, reference: 10)) == .down)
        #expect(EnergyTrend.of(summary(11, reference: 10)) == .up)
        #expect(EnergyTrend.of(summary(10.04, reference: 10)) == .flat)
        #expect(EnergyTrend.of(summary(9, reference: nil)) == nil)
        // Journée incomplète : pas de tendance, donc ni flèche ni « = ».
        #expect(EnergyTrend.of(summary(5, reference: 10, missing: 12)) == nil)
        #expect(EnergyTrend.down.symbol == "arrow.down.right")
    }

    @Test func peakSlotIsTheFirstHighestHalfHour() {
        let points = [200.0, 900, 900, 300].enumerated().map { index, watts in
            EnergyPoint(start: day.addingTimeInterval(Double(index) * 1800), watts: watts)
        }
        var curve = EnergyDay(date: day, points: points, totalKWh: 1.15, maxPowerW: 2400, maxPowerAt: day)
        #expect(curve.peakSlot == day.addingTimeInterval(1800))
        curve.hasCurve = false
        #expect(curve.peakSlot == nil)
        #expect(energyDay(day, kWh: 0).peakSlot == nil)
    }

    @Test func valueAndUnitSplitOnTheNonBreakingSpace() {
        let format = EnergyFormat(time: .paris)
        func split(_ text: String) -> [String] {
            let parts = EnergyFormat.valueAndUnit(text)
            return [parts.value, parts.unit]
        }
        #expect(split(format.kWh(12.4)) == ["12,4", "kWh"])
        #expect(split(format.euros(2.5)) == ["2,50", "€"])
        #expect(split(format.power(850)) == ["850", "W"])
        #expect(split("--") == ["--", ""])
    }
}

struct LampPlacementRulesTests {
    func light(_ id: String, isOn: Bool = true, colorHex: String? = nil, reachable: Bool = true) -> Light {
        Light(id: id, name: id.uppercased(), isOn: isOn, brightness: 60, colorHex: colorHex, supportsColor: true,
              supportsTemperature: true, isReachable: reachable)
    }

    @Test func unplacedLampsComeFirstInBridgeOrder() {
        let lights = [light("a"), light("b"), light("c"), light("d")]
        var layout = LampLayout()
        layout.place(lights[0], x: 1, y: 1)
        layout.place(lights[2], x: 2, y: 2)
        let rows = LampPlacementRules.rows(lights, layout: layout)
        #expect(rows.map(\.id) == ["b", "d", "a", "c"])
        #expect(rows.map(\.isPlaced) == [false, false, true, true])
    }

    @Test func onlyReachableDimmableLampsBlink() {
        #expect(LampPlacementRules.canBlink(light("a"), chargerId: "prise"))
        #expect(!LampPlacementRules.canBlink(light("prise"), chargerId: "prise"))
        #expect(!LampPlacementRules.canBlink(light("a", reachable: false), chargerId: nil))
        // Prise sans variateur ni couleur : basculer son relais couperait l'appareil branché.
        let plug = Light(id: "p", name: "Prise", isOn: true, brightness: 100, supportsColor: false,
                         supportsTemperature: false, supportsDimming: false, isReachable: true)
        #expect(!LampPlacementRules.canBlink(plug, chargerId: nil))
        var white = plug
        white.supportsDimming = true
        #expect(LampPlacementRules.canBlink(white, chargerId: nil))
    }

    @Test func swatchShowsTheRealColorOnlyWhenLit() {
        #expect(LampPlacementRules.swatchHex(light("a", colorHex: "#FF4F93")) == "#FF4F93")
        #expect(LampPlacementRules.swatchHex(light("a")) == LampPlacementRules.warmWhiteHex)
        #expect(LampPlacementRules.swatchHex(light("a", isOn: false, colorHex: "#FF4F93")) == nil)
        #expect(LampPlacementRules.swatchHex(light("a", colorHex: "#FF4F93", reachable: false)) == nil)
    }
}

struct GoodNightStepTextTests {
    @Test func stepDetailAndSpokenText() {
        #expect(GoodNightStepText.detail(.pending) == nil)
        #expect(GoodNightStepText.detail(.done("3 lampes")) == "3 lampes")
        #expect(GoodNightStepText.detail(.skipped(" ")) == nil)
        #expect(GoodNightStepText.spoken(.lights, number: 1, state: .done("3 lampes"))
                == "Étape 1, Lumières en fondu, faite : 3 lampes")
        #expect(GoodNightStepText.spoken(.music, number: 3, state: .pending) == "Étape 3, Musique en pause, à venir")
        #expect(GoodNightStepText.spoken(.bedside, number: 2, state: .failed("Lampe introuvable"))
                == "Étape 2, Chevet tamisé, en échec : Lampe introuvable")
    }

    @Test func forecastMentionsRainFromTheThreshold() {
        let format = FrenchFormat(time: .paris)
        let date = iso("2026-12-09T00:00:00+01:00")
        let dry = DayForecast(date: date, minC: 3.6, maxC: 10.6, weatherCode: 2, precipitationProbabilityMax: 29)
        #expect(GoodNightStepText.spokenForecast(dry, format: format) == "Météo : 11° au plus, 4° au moins")
        var wet = dry
        wet.precipitationProbabilityMax = 30
        #expect(GoodNightStepText.spokenForecast(wet, format: format) == "Météo : 11° au plus, 4° au moins, pluie probable")
    }
}
