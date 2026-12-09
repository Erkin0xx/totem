import Foundation
import Testing
@testable import Totem

struct HueHomeRulesTests {
    private func lamp(_ id: String, room: String? = "salon", on: Bool, reachable: Bool = true) -> Light {
        Light(id: id, name: id, roomId: room, roomName: room, isOn: on, brightness: 50, colorHex: nil, mirek: nil,
              supportsColor: false, supportsTemperature: false, supportsDimming: true, isReachable: reachable)
    }

    private let rooms = [Room(id: "salon", name: "Salon"), Room(id: "bureau", name: "Bureau"),
                         Room(id: "cave", name: "Cave")]

    // MARK: Tuile

    @Test func theChargerPlugDoesNotLightUpItsRoom() {
        let bureau = [lamp("lampe", room: "bureau", on: false), lamp("prise", room: "bureau", on: true)]
        #expect(HueHomeRules.tileState(bureau, chargerId: "prise") == .off)
        #expect(HueHomeRules.tileState(bureau, chargerId: nil) == .partial(lit: 1, total: 2))
        let lit = [lamp("lampe", room: "bureau", on: true), lamp("prise", room: "bureau", on: true)]
        #expect(HueHomeRules.tileState(lit, chargerId: "prise") == .on)
    }

    @Test func aRoomWithOnlyTheChargerReadsOff() {
        #expect(HueHomeRules.tileState([lamp("prise", on: true)], chargerId: "prise") == .off)
    }

    @Test func unreachableOnlyWhenNoShownLampAnswers() {
        let lights = [lamp("a", on: false, reachable: false), lamp("prise", on: true)]
        #expect(HueHomeRules.tileState(lights, chargerId: "prise") == .unreachable)
        #expect(HueHomeRules.tileState(lights + [lamp("b", on: true)], chargerId: "prise") == .partial(lit: 1, total: 2))
    }

    @Test func aTapTurnsOnWhenOnlyTheChargerIsLit() {
        let bureau = [lamp("lampe", room: "bureau", on: false), lamp("prise", room: "bureau", on: true)]
        #expect(HueHomeRules.togglePatch(roomLights: bureau, chargerId: "prise") == LightPatch(on: true))
        let lit = [lamp("lampe", room: "bureau", on: true), lamp("prise", room: "bureau", on: true)]
        #expect(HueHomeRules.togglePatch(roomLights: lit, chargerId: "prise") == LightPatch(on: false))
    }

    // MARK: Bouton général

    @Test func everythingOffOffersToTurnAllOn() {
        let lights = [lamp("a", on: false), lamp("b", room: "bureau", on: false), lamp("prise", room: "bureau", on: true)]
        #expect(HueHomeRules.allSwitch(lights: lights, rooms: rooms, chargerId: "prise") == .allOn)
        #expect(HueAllSwitch.allOn.title == "Tout allumer")
    }

    @Test func anythingLitOffersToTurnAllOff() {
        let lights = [lamp("a", on: true), lamp("b", room: "bureau", on: false)]
        #expect(HueHomeRules.allSwitch(lights: lights, rooms: rooms, chargerId: nil) == .allOff)
        #expect(HueAllSwitch.allOff.title == "Tout éteindre")
    }

    @Test func nothingToCommandDisablesTheButton() {
        #expect(HueHomeRules.allSwitch(lights: [], rooms: rooms, chargerId: nil) == nil)
        #expect(HueHomeRules.allSwitch(lights: [lamp("prise", on: true)], rooms: rooms, chargerId: "prise") == nil)
        #expect(HueHomeRules.allSwitch(lights: [lamp("a", on: false, reachable: false)], rooms: rooms, chargerId: nil) == nil)
        // Des lampes éteintes, mais hors pièce : « Tout allumer » n'allumerait rien.
        #expect(HueHomeRules.allSwitch(lights: [lamp("seule", room: nil, on: false)], rooms: rooms, chargerId: nil) == nil)
    }

    @Test func turningAllOnSkipsTheChargerAndEmptyRooms() {
        let lights = [
            lamp("a", on: false), lamp("b", on: true),
            lamp("prise", room: "bureau", on: false),
            lamp("cave", room: "cave", on: false, reachable: false),
            lamp("seule", room: nil, on: false),
        ]
        #expect(HueHomeRules.roomsToTurnOn(rooms: rooms, lights: lights, chargerId: "prise") == ["salon"])
        let bureau = lights + [lamp("lampe", room: "bureau", on: false)]
        #expect(HueHomeRules.roomsToTurnOn(rooms: rooms, lights: bureau, chargerId: "prise") == ["salon", "bureau"])
    }

    // MARK: Messages d'échec

    @Test func failureMessagesStayShortAndFrench() {
        #expect(HueFailure.message(for: CancellationError()) == nil)
        #expect(HueFailure.message(for: HueError.sceneFailed) == "La scène n'a pas pu être lancée.")
        #expect(HueFailure.message(for: HueError.notConnected) == "Hue n'est pas encore relié.")
        #expect(HueFailure.message(for: HTTPError.offline) == "Le pont Hue ne répond pas.")
        #expect(HueFailure.message(for: HTTPError.timeout) == "Le pont Hue ne répond pas.")
        #expect(HueFailure.message(for: HueRequestError.status(403, "")) == HueError.keyRejected.localizedDescription)
        #expect(HueFailure.message(for: HueRequestError.status(500, "x")) == "La commande Hue a échoué.")
    }
}

@MainActor
private final class RunCounter {
    var count = 0
}

@MainActor
struct HueAllSwitchGuardTests {
    let clock = TestClock(Date(timeIntervalSince1970: 1_000))

    /// Double toucher sur « Tout éteindre » : la réponse optimiste retourne le libellé, le second toucher ne doit
    /// rien rallumer.
    @Test func aSecondTapDuringTheCommandIsIgnored() async {
        let demo = DemoHueService()
        let guarded = HueAllSwitchGuard()
        let runs = RunCounter()
        let clock = clock
        let first = Task {
            await guarded.run(.allOff, clock: clock) {
                runs.count += 1
                try? await demo.allOff()
            }
        }
        await letTasksRun()
        #expect(guarded.isBusy)
        #expect(HueHomeRules.allSwitch(lights: demo.lights, rooms: demo.rooms, chargerId: demo.chargerPlugId) == .allOn)
        #expect(guarded.shown(.allOn) == .allOff)
        await guarded.run(.allOn, clock: clock) {
            runs.count += 1
            try? await demo.allOn()
        }
        #expect(runs.count == 1)
        #expect(!demo.hasLightsToTurnOff)
        clock.advance(by: HueAllSwitchGuard.hold)
        await first.value
        #expect(!guarded.isBusy)
        #expect(guarded.shown(.allOn) == .allOn)
    }

    @Test func aSlowCommandReleasesAsSoonAsItEnds() async {
        let guarded = HueAllSwitchGuard()
        let clock = clock
        await guarded.run(.allOn, clock: clock) { clock.advance(by: 3) }
        #expect(!guarded.isBusy)
    }
}

@MainActor
struct DemoHueHomeTests {
    @Test func allOnRelightsEveryRoomButNotTheCharger() async throws {
        let demo = DemoHueService()
        try await demo.allOff()
        try await demo.setLight("demo-prise-chargeur", LightPatch(on: false))
        #expect(HueHomeRules.allSwitch(lights: demo.lights, rooms: demo.rooms, chargerId: demo.chargerPlugId) == .allOn)
        try await demo.allOn()
        #expect(demo.lights.filter { $0.id != "demo-prise-chargeur" }.allSatisfy { $0.isOn })
        #expect(demo.light("demo-prise-chargeur")?.isOn == false)
        #expect(HueHomeRules.allSwitch(lights: demo.lights, rooms: demo.rooms, chargerId: demo.chargerPlugId) == .allOff)
    }

    @Test func theBureauTileIsOffWhileOnlyTheChargerRuns() {
        let demo = DemoHueService()
        #expect(demo.light("demo-prise-chargeur")?.isOn == true)
        #expect(demo.tileState("demo-bureau-piece") == .off)
        #expect(demo.tileState("demo-salon") == .partial(lit: 3, total: 4))
    }

    @Test func aFailedGestureIsShownNotSwallowed() async {
        let demo = DemoHueService()
        await demo.perform("Scène") { try await demo.activateScene("inconnue") }.value
        #expect(demo.lastError == "Scène introuvable.")
        demo.reportFailure(CancellationError())
        #expect(demo.lastError == "Scène introuvable.")
    }
}
