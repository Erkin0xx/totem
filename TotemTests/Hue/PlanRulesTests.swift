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
        #expect(PlanRules.tap(lamp("a", on: true)) == .send(LightPatch(on: false)))
        #expect(PlanRules.tap(lamp("a", on: false)) == .send(LightPatch(on: true)))
        #expect(PlanRules.tap(lamp("a", on: true, reachable: false)) == .openPanel)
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

    @Test func dragIsRelativeAndNeverTurnsOff() {
        // Vers le haut (translation négative), plus clair ; la moitié de la hauteur vaut 50 points.
        #expect(PlanRules.draggedLevel(start: 40, translation: -100, height: 400) == 65)
        #expect(PlanRules.draggedLevel(start: 40, translation: 200, height: 400) == 1)
        #expect(PlanRules.draggedLevel(start: 90, translation: -400, height: 400) == 100)
        #expect(PlanRules.draggedLevel(start: 0, translation: -40, height: 400) == 10)
        #expect(PlanRules.draggedLevel(start: 40, translation: 0, height: 400) == 40)
        #expect(PlanRules.draggedLevel(start: 40, translation: -10, height: 0) == 40)
    }
}

struct PlanSliderDragTests {
    private func drag(_ start: Int, _ dx: CGFloat, _ dy: CGFloat, engaged: Bool = false) -> Int? {
        PlanRules.draggedLevel(start: start, translation: CGSize(width: dx, height: dy), height: 400, engaged: engaged)
    }

    @Test func aSidewaysSwipeSendsNothing() {
        #expect(drag(0, 120, -20) == nil)
        #expect(drag(52, -200, 30) == nil)
    }

    @Test func anOffRoomOnlyWakesUpwards() {
        #expect(drag(0, 0, 40) == nil)
        #expect(drag(0, 0, 0) == nil)
        #expect(drag(0, 2, -40) == 10)
    }

    @Test func noChangeNoSend() {
        #expect(drag(52, 0, -1) == nil)
        #expect(drag(52, 0, -40) == 62)
        #expect(drag(52, 0, 40) == 42)
    }

    @Test func onceEngagedItFollowsTheFinger() {
        #expect(drag(52, 0, 0, engaged: true) == 52)
        #expect(drag(52, 300, 0, engaged: true) == 52)
        #expect(drag(0, 0, 40, engaged: true) == 1)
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
