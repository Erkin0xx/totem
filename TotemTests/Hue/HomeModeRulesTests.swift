import Foundation
import Testing
@testable import Totem

struct HomeModeRulesTests {
    let salon = Room(id: "salon", name: "Salon")
    let chambre = Room(id: "chambre", name: "Chambre")

    private func scene(_ id: String, _ name: String, room: Room? = nil) -> HueScene {
        HueScene(id: id, name: name, roomId: room?.id, roomName: room?.name)
    }

    private func lamp(_ id: String, room: Room, on: Bool = true, _ brightness: Int = 60) -> Light {
        Light(id: id, name: id, roomId: room.id, roomName: room.name, isOn: on, brightness: brightness,
              supportsColor: true, supportsTemperature: true, isReachable: true)
    }

    @Test func defaultsFollowTheNames() {
        let scenes = [scene("cine", "Cinéma", room: salon), scene("jour", "Jour", room: salon),
                      scene("chal", "Chaleureux", room: salon)]
        let modes = HomeModeRules.modes(scenes: scenes, chosen: [nil, nil], homeRooms: [salon])
        #expect(modes.map(\.id) == ["chal", "jour"])
        // « Lumineux » vaut « Jour », sans casse ni accents.
        let bright = [scene("a", "Détente"), scene("b", "LUMINEUX"), scene("c", "chaleureuse")]
        #expect(HomeModeRules.modes(scenes: bright, chosen: [], homeRooms: []).map(\.id) == ["c", "b"])
    }

    @Test func withoutMatchingNamesTheFirstTwoScenes() {
        let scenes = [scene("a", "Cinéma"), scene("b", "Lecture"), scene("c", "Nuit")]
        #expect(HomeModeRules.modes(scenes: scenes, chosen: [nil, nil], homeRooms: []).map(\.id) == ["a", "b"])
        // Une scène nommée pour l'autre bouton ne prend pas la place du premier.
        let half = [scene("a", "Jour"), scene("b", "Lecture")]
        #expect(HomeModeRules.modes(scenes: half, chosen: [nil, nil], homeRooms: []).map(\.id) == ["b", "a"])
    }

    @Test func theHomeRoomsComeFirst() {
        let scenes = [scene("ch", "Chaleureux", room: chambre), scene("sa", "Chaleureux", room: salon),
                      scene("j", "Jour", room: salon)]
        #expect(HomeModeRules.modes(scenes: scenes, chosen: [nil, nil], homeRooms: [salon, chambre]).map(\.id)
                == ["sa", "j"])
    }

    @Test func aChosenSceneWinsAndNeverTwice() {
        let scenes = [scene("chal", "Chaleureux"), scene("jour", "Jour"), scene("cine", "Cinéma")]
        #expect(HomeModeRules.modes(scenes: scenes, chosen: ["cine", nil], homeRooms: []).map(\.id) == ["cine", "jour"])
        #expect(HomeModeRules.modes(scenes: scenes, chosen: [nil, "chal"], homeRooms: []).map(\.id) == ["cine", "chal"])
        // Une scène disparue du pont : retour au choix automatique.
        #expect(HomeModeRules.modes(scenes: scenes, chosen: ["gone", nil], homeRooms: []).map(\.id) == ["chal", "jour"])
        #expect(HomeModeRules.modes(scenes: [scene("x", "Seule")], chosen: [nil, nil], homeRooms: []).map(\.id) == ["x"])
        #expect(HomeModeRules.modes(scenes: [], chosen: [nil, nil], homeRooms: []).isEmpty)
    }

    @Test func theModeStaysMarkedUntilTheRoomChanges() {
        let lights = [lamp("a", room: salon, 60), lamp("b", room: salon, 40), lamp("c", room: chambre, on: false)]
        let launched = HomeModeMark(sceneId: "chal", roomId: salon.id, states: nil)
        // Le temps que la scène s'installe, le mode est marqué.
        #expect(HomeModeRules.isActive(launched, sceneId: "chal", lights: lights, chargerId: nil))
        #expect(!HomeModeRules.isActive(launched, sceneId: "jour", lights: lights, chargerId: nil))
        let mark = HomeModeRules.settled(launched, lights: lights, chargerId: nil)
        #expect(HomeModeRules.isActive(mark, sceneId: "chal", lights: lights, chargerId: nil))
        // Arrondi du pont toléré ; une autre pièce ne compte pas.
        var rounded = lights
        rounded[0].brightness = 63
        rounded[2].isOn = true
        #expect(HomeModeRules.isActive(mark, sceneId: "chal", lights: rounded, chargerId: nil))
        // Curseur déplacé, lampe éteinte, pièce éteinte : plus marqué.
        var dimmed = lights
        dimmed[0].brightness = 30
        #expect(!HomeModeRules.isActive(mark, sceneId: "chal", lights: dimmed, chargerId: nil))
        var oneOff = lights
        oneOff[1].isOn = false
        #expect(!HomeModeRules.isActive(mark, sceneId: "chal", lights: oneOff, chargerId: nil))
        #expect(!HomeModeRules.isActive(nil, sceneId: "chal", lights: lights, chargerId: nil))
    }

    @Test func theChargerPlugNeverCounts() {
        let plug = Light(id: "plug", name: "Prise", roomId: salon.id, roomName: salon.name, isOn: true,
                         brightness: 100, supportsColor: false, supportsTemperature: false, supportsDimming: false,
                         isReachable: true)
        let lights = [lamp("a", room: salon), plug]
        let mark = HomeModeRules.settled(HomeModeMark(sceneId: "s", roomId: salon.id, states: nil), lights: lights,
                                         chargerId: "plug")
        var unplugged = lights
        unplugged[1].isOn = false
        #expect(HomeModeRules.isActive(mark, sceneId: "s", lights: unplugged, chargerId: "plug"))
    }
}
