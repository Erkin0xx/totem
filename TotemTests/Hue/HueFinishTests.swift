import Foundation
import Testing
@testable import Totem

/// Pont factice plus riche que `HueFixtures` : la prise du chargeur dans le Salon, et des scènes qui couvrent toute
/// la pièce, prise comprise (éteinte dans « Lecture », allumée dans « Jour »), ou sans action connue (« Ambiance »).
enum HueFinishFixtures {
    typealias F = HueFixtures
    static let chargerId = "4c3b2a19-0f8e-4d7c-b6a5-948372615a0b"
    static let chargerDeviceId = "e1d2c3b4-a596-4877-8695-a4b3c2d1e0f9"
    static let lectureId = "1a2b3c4d-5e6f-4a7b-8c9d-0e1f2a3b4c5d"
    static let jourId = "2b3c4d5e-6f7a-4b8c-9d0e-1f2a3b4c5d6e"
    static let ambianceId = "3c4d5e6f-7a8b-4c9d-8e1f-2a3b4c5d6e7f"

    static let lights = """
    {"errors": [], "data": [
      {
        "id": "\(F.colorLightId)",
        "owner": {"rid": "\(F.colorDeviceId)", "rtype": "device"},
        "metadata": {"name": "Lampadaire", "archetype": "floor_shade"},
        "on": {"on": true},
        "dimming": {"brightness": 69.57},
        "color_temperature": {"mirek": null, "mirek_valid": false, "mirek_schema": {"mirek_minimum": 153, "mirek_maximum": 500}},
        "color": {"xy": {"x": 0.64, "y": 0.33}, "gamut_type": "C"},
        "type": "light"
      },
      {
        "id": "\(F.whiteLightId)",
        "owner": {"rid": "25f1f7e4-e409-4b64-a1d7-8186916de2d6", "rtype": "device"},
        "metadata": {"name": "Bureau", "archetype": "sultan_bulb"},
        "on": {"on": false},
        "dimming": {"brightness": 40},
        "color_temperature": {"mirek": 366, "mirek_valid": true, "mirek_schema": {"mirek_minimum": 153, "mirek_maximum": 454}},
        "type": "light"
      },
      {
        "id": "\(F.orphanLightId)",
        "owner": {"rid": "a91cde76-1d98-400c-873d-12f241f26145", "rtype": "device"},
        "metadata": {"name": "Prise", "archetype": "plug"},
        "on": {"on": true},
        "type": "light"
      },
      {
        "id": "\(chargerId)",
        "owner": {"rid": "\(chargerDeviceId)", "rtype": "device"},
        "metadata": {"name": "Chargeur", "archetype": "plug"},
        "on": {"on": true},
        "type": "light"
      }
    ]}
    """

    static let devices = """
    {"errors": [], "data": [
      {"id": "\(F.colorDeviceId)", "metadata": {"name": "Lampadaire"},
       "services": [{"rid": "\(F.colorLightId)", "rtype": "light"}], "type": "device"},
      {"id": "25f1f7e4-e409-4b64-a1d7-8186916de2d6", "metadata": {"name": "Bureau"},
       "services": [{"rid": "\(F.whiteLightId)", "rtype": "light"}], "type": "device"},
      {"id": "\(chargerDeviceId)", "metadata": {"name": "Chargeur"},
       "services": [{"rid": "\(chargerId)", "rtype": "light"}], "type": "device"}
    ]}
    """

    static let rooms = """
    {"errors": [], "data": [
      {
        "id": "\(F.roomId)",
        "metadata": {"name": "Salon", "archetype": "living_room"},
        "children": [
          {"rid": "\(F.colorDeviceId)", "rtype": "device"},
          {"rid": "25f1f7e4-e409-4b64-a1d7-8186916de2d6", "rtype": "device"},
          {"rid": "\(chargerDeviceId)", "rtype": "device"}
        ],
        "services": [{"rid": "\(F.roomGroupId)", "rtype": "grouped_light"}],
        "type": "room"
      }
    ]}
    """

    static let scenes = """
    {"errors": [], "data": [
      {
        "id": "\(F.sceneId)",
        "metadata": {"name": "Soirée"},
        "group": {"rid": "\(F.roomId)", "rtype": "room"},
        "actions": [
          {"target": {"rid": "\(F.whiteLightId)", "rtype": "light"},
           "action": {"on": {"on": true}, "dimming": {"brightness": 35}, "color_temperature": {"mirek": 400}}}
        ],
        "type": "scene"
      },
      {
        "id": "\(lectureId)",
        "metadata": {"name": "Lecture"},
        "group": {"rid": "\(F.roomId)", "rtype": "room"},
        "actions": [
          {"target": {"rid": "\(F.colorLightId)", "rtype": "light"},
           "action": {"on": {"on": true}, "dimming": {"brightness": 80}}},
          {"target": {"rid": "\(F.whiteLightId)", "rtype": "light"},
           "action": {"on": {"on": true}, "dimming": {"brightness": 50}, "color_temperature": {"mirek": 300}}},
          {"target": {"rid": "\(chargerId)", "rtype": "light"}, "action": {"on": {"on": false}}}
        ],
        "type": "scene"
      },
      {
        "id": "\(jourId)",
        "metadata": {"name": "Jour"},
        "group": {"rid": "\(F.roomId)", "rtype": "room"},
        "actions": [
          {"target": {"rid": "\(F.colorLightId)", "rtype": "light"},
           "action": {"on": {"on": true}, "dimming": {"brightness": 100}}},
          {"target": {"rid": "\(F.whiteLightId)", "rtype": "light"},
           "action": {"on": {"on": true}, "dimming": {"brightness": 100}, "color_temperature": {"mirek": 250}}},
          {"target": {"rid": "\(chargerId)", "rtype": "light"}, "action": {"on": {"on": true}}}
        ],
        "type": "scene"
      },
      {
        "id": "\(ambianceId)",
        "metadata": {"name": "Ambiance"},
        "group": {"rid": "\(F.roomId)", "rtype": "room"},
        "type": "scene"
      }
    ]}
    """

    static var responses: [String: String] {
        var all = F.responses
        all["light"] = lights
        all["device"] = devices
        all["room"] = rooms
        all["scene"] = scenes
        all["zigbee_connectivity"] = #"{"errors": [], "data": []}"#
        return all
    }
}

/// Lot « Finitions Hue » (décision 004, révision du même nom).
@MainActor
struct HueFinishTests {
    typealias F = HueFixtures
    typealias R = HueFinishFixtures

    let clock = TestClock(Date(timeIntervalSince1970: 1_000))
    let transport = FakeHueTransport(resources: HueFinishFixtures.responses)
    let secrets = InMemorySecretStore()
    let settings = SettingsStore(store: InMemoryLocalStore())

    let groupPath = "/clip/v2/resource/grouped_light/\(HueFixtures.roomGroupId)"
    let chargerPath = "/clip/v2/resource/light/\(HueFinishFixtures.chargerId)"

    func scenePath(_ id: String) -> String { "/clip/v2/resource/scene/\(id)" }
    func lightPath(_ id: String) -> String { "/clip/v2/resource/light/\(id)" }

    func startConnected(charger: Light.ID? = nil) async throws -> LiveHueService {
        try? secrets.set("cle-totem", for: .hueApplicationKey)
        try? secrets.set(transport.fingerprint, for: .hueCertificateFingerprint)
        settings.value.hue.bridgeHost = "192.168.1.20"
        settings.value.hue.chargerPlugId = charger
        let environment = ServiceEnvironment(clock: clock, time: .paris, secrets: secrets, store: InMemoryLocalStore(),
                                             http: URLSessionTransport(), defaultMode: .live)
        let service = LiveHueService(environment: environment, settings: settings, transport: transport,
                                     discovery: FakeBridgeDiscovery())
        await service.start()
        try #require(await waitUntil { service.connection == .connected && transport.openStreams == 1 })
        return service
    }

    func advance(_ seconds: TimeInterval, step: TimeInterval = 0.1) async {
        var elapsed = 0.0
        while elapsed < seconds - 1e-9 {
            await letTasksRun()
            clock.advance(by: step)
            elapsed += step
            try? await Task.sleep(for: .milliseconds(1))
        }
        await letTasksRun()
    }

    // MARK: 1. Pièce partielle qu'on assombrit

    /// Salon de la démo à « 3 sur 4 » (le Bureau éteint) : baisser son curseur, à l'accueil, au Plan ou par
    /// VoiceOver, ne rallume pas le Bureau. Les deux curseurs passent par la même règle.
    @Test func loweringAPartialRoomLeavesItsOffLampOff() async throws {
        let demo = DemoHueService()
        #expect(demo.tileState("demo-salon") == .partial(lit: 3, total: 4))
        try await demo.setRoom("demo-salon", demo.roomBrightnessPatch("demo-salon", level: 20))
        #expect(demo.light("demo-bureau")?.isOn == false)
        #expect(demo.light("demo-lampadaire")?.brightness == 20)
        try await demo.setRoom("demo-salon", demo.roomBrightnessPatch("demo-salon", level: 90))
        #expect(demo.light("demo-bureau")?.isOn == false)
        #expect(demo.tileState("demo-salon") == .partial(lit: 3, total: 4))
    }

    @Test func aDarkRoomLightsUpAtTheSliderLevel() async throws {
        let demo = DemoHueService()
        #expect(demo.tileState("demo-chambre") == .off)
        try await demo.setRoom("demo-chambre", demo.roomBrightnessPatch("demo-chambre", level: 30))
        #expect(demo.tileState("demo-chambre") == .on)
        #expect(demo.light("demo-chevet")?.brightness == 30)
        try await demo.setRoom("demo-chambre", demo.roomBrightnessPatch("demo-chambre", level: 0))
        #expect(demo.tileState("demo-chambre") == .off)
    }

    /// Le pont reçoit la luminosité seule : sans `on`, le groupe laisse éteintes les lampes éteintes.
    @Test func aPartialRoomGetsItsBrightnessWithoutOn() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        #expect(service.light(F.whiteLightId)?.isOn == false)
        try await service.setRoom(F.roomId, service.roomBrightnessPatch(F.roomId, level: 30))
        #expect(transport.puts.last?.path == groupPath)
        #expect(transport.puts.last?.body == ["dimming": ["brightness": 30]])
        #expect(service.light(F.whiteLightId)?.isOn == false)
        #expect(service.light(F.whiteLightId)?.brightness == 40)
        #expect(service.light(F.colorLightId)?.brightness == 30)
    }

    /// Seule une prise non graduable est allumée : la pièce compte comme éteinte pour le curseur, qui l'allume.
    @Test func aRoomLitOnlyByAPlugLightsUpAtTheSlider() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.setLight(F.colorLightId, LightPatch(on: false))
        #expect(service.light(R.chargerId)?.isOn == true)
        #expect(service.roomBrightnessPatch(F.roomId, level: 30) == LightPatch(on: true, brightness: 30))
    }

    // MARK: 2. Scène remplacée par la même scène

    /// « Soirée » partie, relancée de l'accueil (elle attend sa seconde), puis du Plan : les deux lanceurs
    /// l'apprennent partie, une seule requête de plus part.
    @Test func theSameSceneRelaunchedElsewhereCountsAsSentForBoth() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        #expect(try await service.activateScene(F.sceneId))
        await advance(0.2)
        let home = Task { try await service.activateScene(F.sceneId) }
        await advance(0.2)
        let plan = Task { try await service.activateScene(F.sceneId) }
        await advance(1.2)
        #expect(try await home.value)
        #expect(try await plan.value)
        #expect(transport.puts.filter { $0.path == scenePath(F.sceneId) }.count == 2)
        #expect(service.lastError == nil)
    }

    /// Remplacée par une autre scène de la pièce : le premier lanceur apprend qu'elle n'est pas partie.
    @Test func anotherSceneReplacingAPendingOneReportsIt() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        #expect(try await service.activateScene(F.sceneId))
        await advance(0.2)
        let soiree = Task { try await service.activateScene(F.sceneId) }
        await advance(0.2)
        let lecture = Task { try await service.activateScene(R.lectureId) }
        await advance(1.2)
        #expect(try await soiree.value == false)
        #expect(try await lecture.value)
        #expect(transport.puts.map(\.path) == [scenePath(F.sceneId), scenePath(R.lectureId)])
    }

    // MARK: 3. Prise du chargeur après l'échec d'une scène

    /// Rappel en échec (le pont a pu le jouer quand même) d'une scène dont on ne sait pas ce qu'elle fait de la
    /// prise : la prise reçoit tout de même l'état de la règle de charge, et l'échec de la scène s'affiche.
    @Test func aFailedSceneStillRestoresTheChargerPlug() async throws {
        let service = try await startConnected(charger: R.chargerId)
        defer { service.stop() }
        transport.setFailingPath(scenePath(R.ambianceId))
        let scene = Task { try await service.activateScene(R.ambianceId) }
        await advance(0.5)
        await #expect(throws: HueError.sceneFailed) { try await scene.value }
        #expect(transport.puts.map(\.path) == [scenePath(R.ambianceId), chargerPath])
        #expect(transport.puts.last?.body == ["on": ["on": true]])
        #expect(service.light(R.chargerId)?.isOn == true)
        #expect(service.lastError == HueError.sceneFailed.localizedDescription)
    }

    /// « Soirée » a des actions connues et ne nomme pas la prise : même en échec, son rappel ne l'a pas touchée, rien
    /// à rétablir.
    @Test func aFailedSceneThatDoesNotNameThePlugLeavesItAlone() async throws {
        let service = try await startConnected(charger: R.chargerId)
        defer { service.stop() }
        transport.setFailingPath(scenePath(F.sceneId))
        let scene = Task { try await service.activateScene(F.sceneId) }
        await advance(0.5)
        await #expect(throws: HueError.sceneFailed) { try await scene.value }
        #expect(transport.puts.map(\.path) == [scenePath(F.sceneId)])
    }

    @Test func aFailedSceneThatSwitchesThePlugRestoresIt() async throws {
        let service = try await startConnected(charger: R.chargerId)
        defer { service.stop() }
        transport.setFailingPath(scenePath(R.lectureId))
        let scene = Task { try await service.activateScene(R.lectureId) }
        await advance(0.5)
        await #expect(throws: HueError.sceneFailed) { try await scene.value }
        #expect(transport.puts.map(\.path) == [scenePath(R.lectureId), chargerPath])
        #expect(transport.puts.last?.body == ["on": ["on": true]])
    }

    /// Rappel lent : la règle de charge coupe la prise pendant qu'il attend sa réponse, sa commande part et se
    /// termine. Le rappel fini, la prise n'est pas rallumée : ce serait un état plus ancien.
    @Test func aChargeCommandDuringASlowRecallIsNotUndone() async throws {
        let service = try await startConnected(charger: R.chargerId)
        defer { service.stop() }
        transport.hold(scenePath(R.lectureId))
        let scene = Task { try await service.activateScene(R.lectureId) }
        #expect(await waitUntil { transport.puts.count == 1 })
        let charge = Task { try await service.setLight(R.chargerId, LightPatch(on: false)) }
        await advance(1.5)
        try await charge.value
        #expect(transport.puts.map(\.path) == [scenePath(R.lectureId), chargerPath])
        transport.releaseHeld()
        #expect(try await scene.value)
        await advance(0.5)
        #expect(transport.puts.filter { $0.path == chargerPath }.count == 1)
        #expect(service.light(R.chargerId)?.isOn == false)
    }

    // MARK: 4. Coupure brève de la prise : rappel puis rétablissement (décision 004)

    /// « Lecture » éteint la prise du chargeur, allumée : la scène est rappelée, puis la prise rallumée aussitôt.
    @Test func aSceneThatCutsTheChargerIsRecalledThenRestored() async throws {
        let service = try await startConnected(charger: R.chargerId)
        defer { service.stop() }
        let scene = Task { try await service.activateScene(R.lectureId) }
        await advance(0.5)
        #expect(try await scene.value)
        #expect(transport.puts.map(\.path) == [scenePath(R.lectureId), chargerPath])
        #expect(transport.puts.last?.body == ["on": ["on": true]])
        #expect(service.light(R.chargerId)?.isOn == true)
        #expect(service.lastError == nil)
    }

    /// « Jour » laisse la prise allumée comme elle l'est : vrai rappel de scène, rien à rétablir.
    @Test func aSceneThatKeepsTheChargerAsIsIsRecalled() async throws {
        let service = try await startConnected(charger: R.chargerId)
        defer { service.stop() }
        let scene = Task { try await service.activateScene(R.jourId) }
        await advance(0.5)
        #expect(try await scene.value)
        #expect(transport.puts.map(\.path) == [scenePath(R.jourId)])
        #expect(service.light(R.chargerId)?.isOn == true)
    }

    // MARK: 5. Scène et commande d'une lampe hors de ses actions

    /// « Soirée » ne règle que le Bureau : la couleur du Lampadaire qui attend son tour est gardée.
    @Test func aSceneKeepsThePendingCommandOfALampOutsideItsActions() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.setLight(F.orphanLightId, LightPatch(on: false))
        let color = Task { try await service.setLight(F.colorLightId, LightPatch(colorHex: "#5AA9FF")) }
        await letTasksRun()
        let scene = Task { try await service.activateScene(F.sceneId) }
        await advance(1.5)
        try await color.value
        #expect(try await scene.value)
        #expect(transport.puts.contains { $0.path == lightPath(F.colorLightId) })
        #expect(service.light(F.colorLightId)?.colorHex == "#5AA9FF")
        #expect(service.light(F.whiteLightId)?.mirek == 400)
    }

    /// La couleur du Bureau attend son tour, puis « Soirée », qui règle le Bureau : la couleur est retirée, la scène
    /// part seule.
    @Test func aSceneDropsThePendingCommandOfALampItSets() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.setLight(F.orphanLightId, LightPatch(on: false))
        let white = Task { try await service.setLight(F.whiteLightId, LightPatch(mirek: 250)) }
        await letTasksRun()
        let scene = Task { try await service.activateScene(F.sceneId) }
        await advance(1.5)
        try await white.value
        #expect(try await scene.value)
        #expect(!transport.puts.contains { $0.path == lightPath(F.whiteLightId) })
        #expect(transport.puts.last?.path == scenePath(F.sceneId))
        #expect(service.light(F.whiteLightId)?.mirek == 400)
    }

    /// « Lecture » règle toute la pièce : l'extinction en attente est retirée, la scène part seule.
    @Test func aSceneCoveringTheRoomStillReplacesItsPendingCommand() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.setRoom(F.roomId, LightPatch(on: true))
        await advance(0.2)
        let off = Task { try await service.setRoom(F.roomId, LightPatch(on: false)) }
        await advance(0.2)
        let scene = Task { try await service.activateScene(R.lectureId) }
        await advance(1.5)
        try await off.value
        #expect(try await scene.value)
        #expect(transport.puts.map(\.path) == [groupPath, scenePath(R.lectureId)])
        #expect(service.light(F.colorLightId)?.isOn == true)
    }

    // MARK: 7. Marque d'une scène passée par le vrai service

    @Test func aSceneSentThroughTheBridgeKeepsItsMark() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        let launcher = SceneLauncher(scope: .perRoom)
        let scene = try #require(service.scenes.first { $0.id == F.sceneId })
        let settle = launcher.activate(scene, hue: service, clock: clock)
        await advance(1.2)
        await settle.value
        #expect(launcher.marks[F.roomId]?.states != nil)
        #expect(launcher.isActive(scene, lights: service.lights, chargerId: service.chargerPlugId))
    }

    /// Scène encore en attente quand le service s'arrête (file vidée par `cancelAll`) : la marque s'efface.
    @Test func aSceneDroppedByStopLosesItsMark() async throws {
        let service = try await startConnected()
        #expect(try await service.activateScene(F.sceneId))
        await advance(0.2)
        let launcher = SceneLauncher(scope: .perRoom)
        let scene = try #require(service.scenes.first { $0.id == F.sceneId })
        let settle = launcher.activate(scene, hue: service, clock: clock)
        await letTasksRun()
        #expect(launcher.marks[F.roomId]?.sceneId == F.sceneId)
        service.stop()
        await settle.value
        #expect(launcher.marks[F.roomId] == nil)
        #expect(transport.puts.count == 1)
        #expect(service.lastError == nil)
    }
}

@MainActor
struct HueCommandLaneFinishTests {
    let clock = TestClock(Date(timeIntervalSince1970: 1))

    /// La même scène relancée avant son départ : la commande en attente est rejointe, pas remplacée, et part une fois.
    @Test func theSameIdentityJoinsThePendingCommand() async throws {
        let lane = HueCommandLane(minInterval: 1, clock: clock)
        var sent: [String] = []
        let busy = Task { try await lane.run { sent.append("groupe") } }
        await letTasksRun(5)
        let older = Task { try await lane.run(replacingKey: "scene/salon", identity: "soiree") { sent.append("Soirée 1") } }
        await letTasksRun(5)
        let newer = Task { try await lane.run(replacingKey: "scene/salon", identity: "soiree") { sent.append("Soirée 2") } }
        await letTasksRun(5)
        for _ in 0..<3 {
            await letTasksRun()
            clock.advance(by: 1)
        }
        try await busy.value
        try await older.value
        try await newer.value
        #expect(sent == ["groupe", "Soirée 2"])
    }
}
