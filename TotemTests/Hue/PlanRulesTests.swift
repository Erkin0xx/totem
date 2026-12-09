import CoreGraphics
import Foundation
import Testing
@testable import Totem

struct PlanRulesTests {
    private func lamp(_ id: String, room: String? = "salon", on: Bool = false, reachable: Bool = true) -> Light {
        Light(id: id, name: id, roomId: room, roomName: room, isOn: on, brightness: 50, colorHex: nil, mirek: nil,
              supportsColor: false, supportsTemperature: false, supportsDimming: true, isReachable: reachable)
    }

    private func scene(_ id: String, _ name: String, room: String? = "salon") -> HueScene {
        HueScene(id: id, name: name, roomId: room, roomName: room)
    }

    private let salon = Room(id: "salon", name: "Salon", groupedLightId: "g-salon")
    private let chambre = Room(id: "chambre", name: "Chambre", groupedLightId: "g-chambre")

    // MARK: Forme

    @Test func upToThreeRoomsSideBySideThenAList() {
        #expect(PlanRules.layout(entryCount: 0) == .columns(1))
        #expect(PlanRules.layout(entryCount: 1) == .columns(1))
        #expect(PlanRules.layout(entryCount: 2) == .columns(2))
        #expect(PlanRules.layout(entryCount: 3) == .columns(3))
        #expect(PlanRules.layout(entryCount: 4) == .list)
        #expect(PlanRules.layout(entryCount: 5) == .list)
    }

    @Test func sliderIsWideWhenTheCardIs() {
        #expect(PlanRules.sliderWidth(.columns(1)) > PlanRules.sliderWidth(.columns(2)))
        #expect(PlanRules.sliderWidth(.columns(2)) > PlanRules.sliderWidth(.columns(3)))
        #expect(PlanRules.sliderWidth(.columns(3)) >= 88)
        #expect(PlanRules.maxLampRows(.columns(2)) == 2)
        #expect(PlanRules.maxLampRows(.list) == 3)
    }

    @Test func lampColumnsFollowTheWidth() {
        // Carte de deux pièces sur l'iPad : environ 470 pt de contenu, trois tuiles.
        #expect(PlanRules.lampColumns(width: 470, spacing: 12) == 3)
        #expect(PlanRules.lampColumns(width: 300, spacing: 12) == 2)
        #expect(PlanRules.lampColumns(width: 100, spacing: 12) == 1)
        #expect(PlanRules.lampColumns(width: 0, spacing: 12) == 1)
        #expect(PlanRules.lampColumns(width: .infinity, spacing: 12) == 1)
    }

    @Test func lampRowsRoundUp() {
        #expect(PlanRules.lampRows(count: 0, columns: 3) == 0)
        #expect(PlanRules.lampRows(count: 3, columns: 3) == 1)
        #expect(PlanRules.lampRows(count: 4, columns: 3) == 2)
        #expect(PlanRules.lampRows(count: 2, columns: 0) == 2)
    }

    // MARK: Pièces et lampes

    @Test func theChargerPlugNeverBecomesATile() {
        let lights = [lamp("lampadaire"), lamp("prise", on: true)]
        let lamps = PlanRules.lamps(of: .room(salon), lights: lights, rooms: [salon], chargerId: "prise")
        #expect(lamps.map(\.id) == ["lampadaire"])
    }

    @Test func lampsOutsideAnyRoomGetTheirOwnEntry() {
        let lights = [lamp("a"), lamp("perdue", room: nil), lamp("ancienne", room: "cave"), lamp("prise", room: nil)]
        let entries = PlanRules.entries(rooms: [salon, chambre], lights: lights, chargerId: "prise")
        #expect(entries == [.room(salon), .room(chambre), .unassigned])
        let lamps = PlanRules.lamps(of: .unassigned, lights: lights, rooms: [salon, chambre], chargerId: "prise")
        #expect(lamps.map(\.id) == ["perdue", "ancienne"])
        #expect(PlanRoomEntry.unassigned.name == "Autres lampes")
    }

    @Test func aRoomHoldingOnlyTheChargerIsLeftOut() {
        let bureau = Room(id: "bureau", name: "Bureau", groupedLightId: "g-bureau")
        let vide = Room(id: "vide", name: "Vide")
        let lights = [lamp("a"), lamp("prise", room: "bureau", on: true)]
        #expect(PlanRules.entries(rooms: [salon, bureau, vide], lights: lights, chargerId: "prise")
            == [.room(salon), .room(vide)])
    }

    @Test func noExtraEntryWhenEveryLampHasARoom() {
        let lights = [lamp("a"), lamp("prise", room: nil)]
        #expect(PlanRules.entries(rooms: [salon], lights: lights, chargerId: "prise") == [.room(salon)])
    }

    @Test func entryIdsDoNotCollide() {
        let odd = Room(id: "unassigned", name: "Bizarre")
        #expect(PlanRoomEntry.room(odd).id != PlanRoomEntry.unassigned.id)
    }

    // MARK: Scènes

    @Test func erkisSalonFeaturesWarmAndDay() {
        let scenes = [scene("cinema", "Cinéma"), scene("jour", "Jour"), scene("chaleureux", "Chaleureux")]
        let split = PlanRules.scenes(roomId: "salon", scenes: scenes, modes: [])
        #expect(split.featured.map(\.id) == ["chaleureux", "jour"])
        #expect(split.others.map(\.id) == ["cinema"])
    }

    @Test func aRoomWithoutDayFillsTheSecondPlace() {
        let scenes = [scene("nuit", "Nuit", room: "chambre"), scene("chal", "Chaleureuse", room: "chambre"),
                      scene("jour", "Jour")]
        let split = PlanRules.scenes(roomId: "chambre", scenes: scenes, modes: [])
        #expect(split.featured.map(\.id) == ["chal", "nuit"])
        #expect(split.others.isEmpty)
    }

    @Test func homeModesInTheRoomWin() {
        let scenes = [scene("chaleureux", "Chaleureux"), scene("jour", "Jour"), scene("lecture", "Lecture")]
        let modes = [scene("lecture", "Lecture"), scene("jour", "Jour")]
        let split = PlanRules.scenes(roomId: "salon", scenes: scenes, modes: modes)
        #expect(split.featured.map(\.id) == ["lecture", "jour"])
        #expect(split.others.map(\.id) == ["chaleureux"])
    }

    @Test func homeModesOfAnotherRoomAreIgnored() {
        let scenes = [scene("chaleureux", "Chaleureux"), scene("jour", "Jour"),
                      scene("nuit", "Nuit", room: "chambre")]
        let modes = [scene("nuit", "Nuit", room: "chambre")]
        let split = PlanRules.scenes(roomId: "salon", scenes: scenes, modes: modes)
        #expect(split.featured.map(\.id) == ["chaleureux", "jour"])
    }

    @Test func roomsWithoutNamedScenesStillShowTwo() {
        let scenes = ["Soirée", "Cinéma", "Lecture", "Détente"].enumerated().map { scene("s\($0.offset)", $0.element) }
        let split = PlanRules.scenes(roomId: "salon", scenes: scenes, modes: [])
        #expect(split.featured.map(\.id) == ["s0", "s1"])
        #expect(split.others.map(\.id) == ["s2", "s3"])
    }

    @Test func zeroOrOneScene() {
        #expect(PlanRules.scenes(roomId: "salon", scenes: [], modes: []) == PlanRoomScenes())
        let one = PlanRules.scenes(roomId: "salon", scenes: [scene("j", "Jour")], modes: [])
        #expect(one.featured.map(\.id) == ["j"])
        #expect(one.others.isEmpty)
    }

    @Test func sceneSymbolsReadTheName() {
        #expect(PlanRules.sceneSymbol("Chaleureux") == "flame")
        #expect(PlanRules.sceneSymbol("JOUR") == "sun.max")
        #expect(PlanRules.sceneSymbol("Nuit") == "moon.stars")
        #expect(PlanRules.sceneSymbol("Cinéma") == "tv")
        #expect(PlanRules.sceneSymbol("Détente") == "sofa")
        #expect(PlanRules.sceneSymbol("Arc-en-ciel") == "sparkles")
    }

    // MARK: Gestes

    @Test func tapTogglesOrOpensTheSettings() {
        #expect(PlanRules.tap(lamp("a", on: true), chargerId: "prise") == .send(LightPatch(on: false)))
        #expect(PlanRules.tap(lamp("a", on: false), chargerId: nil) == .send(LightPatch(on: true)))
        #expect(PlanRules.tap(lamp("a", on: true, reachable: false), chargerId: nil) == .openPanel)
    }

    @Test func theChargerPlugIsNeverToggledByATap() {
        #expect(PlanRules.tap(lamp("prise", on: true), chargerId: "prise") == .openPanel)
        #expect(PlanRules.tap(lamp("prise", on: false), chargerId: "prise") == .openPanel)
    }

    @Test func roomStatusMatchesTheHome() {
        #expect(PlanRules.roomStatus(.on, brightness: 52) == "52\u{202F}%")
        #expect(PlanRules.roomStatus(.on, brightness: nil) == "Allumée")
        #expect(PlanRules.roomStatus(.partial(lit: 2, total: 3), brightness: 40) == "2 sur 3")
        #expect(PlanRules.roomStatus(.off, brightness: 40) == "Éteinte")
        #expect(PlanRules.roomStatus(.unreachable, brightness: nil) == "Injoignable")
    }

    @Test func sliderSitsAtTheBottomWhenOff() {
        #expect(PlanRules.sliderLevel(isOn: false, brightness: 80) == 0)
        #expect(PlanRules.sliderLevel(isOn: true, brightness: 80) == 80)
        #expect(PlanRules.sliderLevel(isOn: true, brightness: nil) == 100)
        #expect(PlanRules.sliderLevel(isOn: true, brightness: 0) == 1)
    }

    @Test func theBottomOfTheSliderTurnsTheRoomOff() {
        #expect(PlanRules.roomPatch(level: 0, isLit: true) == LightPatch(on: false))
        #expect(PlanRules.roomPatch(level: 0, isLit: false) == LightPatch(on: false))
        #expect(PlanRules.roomPatch(level: 1, isLit: false) == LightPatch(on: true, brightness: 1))
        #expect(PlanRules.roomPatch(level: 120, isLit: false) == LightPatch(on: true, brightness: 100))
        #expect(PlanRules.level(0.524) == 52)
        #expect(PlanRules.level(-0.2) == 0)
        #expect(PlanRules.level(1.4) == 100)
    }

    /// Pièce allumée, même en partie : le curseur ne règle que la luminosité, dans les deux sens.
    @Test func theSliderOfALitRoomNeverRelightsALamp() {
        #expect(PlanRules.roomPatch(level: 30, isLit: true) == LightPatch(brightness: 30))
        #expect(PlanRules.roomPatch(level: 100, isLit: true) == LightPatch(brightness: 100))
    }
}

struct VerticalSliderDragTests {
    /// Un premier mouvement sur un curseur de 335 pt (carte d'une pièce sur l'iPad), en niveau de 0 à 100.
    private func drag(_ start: Int, _ dx: CGFloat, _ dy: CGFloat) -> Int? {
        var drag = VerticalSliderDrag()
        return drag.move(value: Double(start) / 100, translation: CGSize(width: dx, height: dy), trackHeight: 335)
            .map(PlanRules.level)
    }

    @Test func aTinyMoveDecidesNothing() {
        #expect(drag(0, 1, -2) == nil)
        #expect(drag(52, 1, -2) == nil)
        #expect(drag(52, 0, -9) == nil)
    }

    @Test func aClearVerticalMoveEngagesAndCountsItsTravel() {
        #expect(drag(0, 3, -14) != nil)
        #expect(drag(0, 3, -14) == 4)
        #expect(drag(52, 0, 33.5) == 42)
    }

    @Test func aSidewaysSwipeNeverEngages() {
        var drag = VerticalSliderDrag()
        #expect(drag.move(value: 0.52, translation: CGSize(width: 12, height: -6), trackHeight: 335) == nil)
        #expect(drag.axis == .horizontal)
        // Le doigt remonte ensuite franchement : c'est toujours un balayage de page.
        #expect(drag.move(value: 0.52, translation: CGSize(width: 12, height: -200), trackHeight: 335) == nil)
        #expect(drag.finish(value: 0.52) == nil)
    }

    @Test func anOffRoomPushedDownStaysOff() {
        var drag = VerticalSliderDrag()
        #expect(drag.move(value: 0, translation: CGSize(width: 0, height: 40), trackHeight: 335) == nil)
        #expect(drag.finish(value: 0) == nil)
    }

    @Test func backToTheBottomTurnsOff() {
        var drag = VerticalSliderDrag()
        let up = drag.move(value: 0, translation: CGSize(width: 0, height: -67), trackHeight: 335)
        #expect(up.map(PlanRules.level) == 20)
        let down = drag.move(value: up ?? 0, translation: CGSize(width: 0, height: 10), trackHeight: 335)
        #expect(down == 0)
        #expect(drag.finish(value: down ?? 1).map(PlanRules.level) == 0)
    }

    @Test func noDeadTravelPastTheTop() {
        var drag = VerticalSliderDrag()
        let top = drag.move(value: 0.9, translation: CGSize(width: 0, height: -200), trackHeight: 335)
        #expect(top == 1)
        // 33,5 pt plus bas que le point le plus haut : dix points de moins tout de suite.
        let back = drag.move(value: top ?? 1, translation: CGSize(width: 0, height: -166.5), trackHeight: 335)
        #expect(back.map(PlanRules.level) == 90)
    }

    @Test func theNextGestureDecidesAgain() {
        var drag = VerticalSliderDrag()
        _ = drag.move(value: 0.5, translation: CGSize(width: 20, height: 0), trackHeight: 335)
        _ = drag.finish(value: 0.5)
        #expect(drag.axis == .undecided)
        #expect(drag.move(value: 0.5, translation: CGSize(width: 0, height: -33.5), trackHeight: 335) != nil)
    }
}

struct PlanListRowTests {
    @Test func rowsShareTheListHeight() {
        // Cinq pièces sur l'iPad : environ 600 pt de liste.
        #expect(PlanRules.listRowHeight(available: 604, count: 5, spacing: 4) == 112)
        #expect(PlanRules.listRowHeight(available: 500, count: 5, spacing: 4) == 96)
        #expect(PlanRules.listRowHeight(available: 600, count: 12, spacing: 4) == 72)
        #expect(PlanRules.listRowHeight(available: 0, count: 5, spacing: 4) == 72)
        #expect(PlanRules.listRowHeight(available: 600, count: 0, spacing: 4) == 72)
    }
}
