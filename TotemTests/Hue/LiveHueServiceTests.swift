import Foundation
import Testing
@testable import Totem

/// Attend une condition remplie par des tâches qui tournent hors du main actor (transport factice).
@MainActor
func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 2) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > deadline { return false }
        try? await Task.sleep(for: .milliseconds(2))
    }
    return true
}

@MainActor
struct LiveHueServiceTests {
    typealias F = HueFixtures

    let clock = TestClock(Date(timeIntervalSince1970: 1_000))
    let transport = FakeHueTransport()
    let secrets = InMemorySecretStore()
    let settings = SettingsStore(store: InMemoryLocalStore())

    func makeService(paired: Bool = true) -> LiveHueService {
        if paired {
            try? secrets.set("cle-totem", for: .hueApplicationKey)
            try? secrets.set(transport.fingerprint, for: .hueCertificateFingerprint)
            settings.value.hue.bridgeHost = "192.168.1.20"
        }
        let environment = ServiceEnvironment(clock: clock, time: .paris, secrets: secrets, store: InMemoryLocalStore(),
                                             http: URLSessionTransport(), defaultMode: .live)
        return LiveHueService(environment: environment, settings: settings, transport: transport, discovery: FakeBridgeDiscovery())
    }

    func startConnected() async throws -> LiveHueService {
        let service = makeService()
        await service.start()
        try #require(await waitUntil { service.connection == .connected && transport.openStreams == 1 })
        return service
    }

    /// Avance l'horloge de test par pas, en laissant tourner les tâches entre deux pas.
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

    @Test func notConfiguredWithoutKey() async {
        let service = makeService(paired: false)
        await service.start()
        #expect(service.connection == .notConfigured)
        await #expect(throws: HueError.notConnected) { try await service.allOff() }
        #expect(transport.sent.isEmpty)
    }

    @Test func startReadsEverythingThenListens() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        #expect(service.lights.map(\.name) == ["Bureau", "Lampadaire", "Prise"])
        #expect(service.rooms.map(\.name) == ["Salon"])
        #expect(service.scenes.map(\.name) == ["Soirée", "Etage"])
        #expect(service.zones.count == 1)
        #expect(service.health == .ok)
        #expect(transport.pinned == transport.fingerprint)
        let gets = transport.sent.filter { $0.method == "GET" }
        #expect(gets.allSatisfy { $0.key == "cle-totem" })
        #expect(Set(gets.map(\.path)).isSuperset(of: ["/clip/v2/resource/light", "/clip/v2/resource/bridge_home", "/eventstream/clip/v2"]))
    }

    @Test func foregroundRestartRereadsAndReopensTheStream() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        let lightReads = transport.sent.filter { $0.path == "/clip/v2/resource/light" }.count
        await service.start()
        #expect(await waitUntil { transport.openStreams == 2 && transport.activeStreams == 1 })
        #expect(await waitUntil { transport.sent.filter { $0.path == "/clip/v2/resource/light" }.count == lightReads + 1 })
        #expect(service.connection == .connected)
    }

    @Test func streamOpensBeforeTheFullRead() async throws {
        let event = #"[{"type":"update","data":[{"id":"\#(F.whiteLightId)","type":"light","on":{"on":true}}]}]"#
        transport.setGreeting("data: " + event + "\n\n")
        let service = try await startConnected()
        defer { service.stop() }
        #expect(transport.sent.first?.path == "/eventstream/clip/v2")
        #expect(await waitUntil { service.light(F.whiteLightId)?.isOn == true })
    }

    @Test func stopClosesTheStreamWithoutRetrying() async throws {
        let service = try await startConnected()
        service.stop()
        #expect(await waitUntil { transport.activeStreams == 0 })
        let sentBefore = transport.sent.count
        await advance(3, step: 0.5)
        #expect(transport.sent.count == sentBefore)
        #expect(transport.openStreams == 1)
    }

    @Test func eventsUpdateTheStateWithoutRereading() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        let readsBefore = transport.sent.count
        let event = #"[{"type":"update","data":[{"id":"\#(F.whiteLightId)","type":"light","on":{"on":true},"dimming":{"brightness":55.0}}]}]"#
        transport.emit("id: 1:0\ndata: ")
        transport.emit(event + "\n\n")
        #expect(await waitUntil { service.light(F.whiteLightId)?.isOn == true })
        #expect(service.light(F.whiteLightId)?.brightness == 55)
        #expect(transport.sent.count == readsBefore)
    }

    @Test func toggleIsOptimisticAndKeptAfterTheResponse() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        let task = Task { try await service.setLight(F.colorLightId, LightPatch(on: false)) }
        await letTasksRun(2)
        #expect(service.light(F.colorLightId)?.isOn == false)
        try await task.value
        #expect(service.light(F.colorLightId)?.isOn == false)
        let put = try #require(transport.puts.last)
        #expect(put.path == "/clip/v2/resource/light/\(F.colorLightId)")
        #expect(put.body == ["on": ["on": false]])
    }

    @Test func failureRevertsAndShowsAMessageForSixSeconds() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        transport.setFailingPuts(true)
        await #expect(throws: HueError.lightDidNotRespond("Lampadaire")) {
            try await service.setLight(F.colorLightId, LightPatch(on: false))
        }
        #expect(service.light(F.colorLightId)?.isOn == true)
        #expect(service.lastError == "Lampadaire n'a pas répondu.")
        await advance(5.5, step: 0.5)
        #expect(service.lastError != nil)
        await advance(1, step: 0.5)
        #expect(service.lastError == nil)
    }

    @Test func sliderCommandsMergeAndTheLastValueWins() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        var tasks: [Task<Void, any Error>] = []
        for brightness in 1...100 {
            tasks.append(Task { try await service.setLight(F.colorLightId, LightPatch(on: true, brightness: brightness)) })
        }
        await letTasksRun()
        #expect(service.light(F.colorLightId)?.brightness == 100)
        await advance(0.3)
        for task in tasks { try await task.value }
        #expect(transport.puts.count <= 6)
        #expect(transport.puts.last?.body == ["on": ["on": true], "dimming": ["brightness": 100]])
        #expect(service.light(F.colorLightId)?.brightness == 100)
    }

    @Test func unsupportedChangesAreRefusedBeforeSending() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        await #expect(throws: HueError.colorUnsupported) {
            try await service.setLight(F.whiteLightId, LightPatch(colorHex: "#FF0000"))
        }
        await #expect(throws: HueError.lightNotFound) { try await service.setLight("inconnue", LightPatch(on: true)) }
        await #expect(throws: HueError.nothingToChange) { try await service.setLight(F.colorLightId, LightPatch(transitionMs: 300)) }
        #expect(transport.puts.isEmpty)
    }

    @Test func roomGoesThroughItsGroup() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.setRoom(F.roomId, LightPatch(on: true, brightness: 40))
        #expect(transport.puts.map(\.path) == ["/clip/v2/resource/grouped_light/\(F.roomGroupId)"])
        #expect(service.lights(in: F.roomId).allSatisfy { $0.isOn && $0.brightness == 40 })
        await #expect(throws: HueError.roomNotFound) { try await service.setRoom("garage", LightPatch(on: true)) }
    }

    @Test func allOffUsesTheHomeGroup() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.allOff()
        #expect(transport.puts.map(\.path) == ["/clip/v2/resource/grouped_light/\(F.homeGroupId)"])
        #expect(service.lights.allSatisfy { !$0.isOn })
    }

    @Test func allOffSparesTheChargerPlug() async throws {
        settings.value.hue.chargerPlugId = F.orphanLightId
        let service = try await startConnected()
        defer { service.stop() }
        try await service.allOff()
        #expect(transport.puts.map(\.path) == ["/clip/v2/resource/grouped_light/\(F.roomGroupId)"])
        #expect(service.light(F.orphanLightId)?.isOn == true)
        #expect(service.light(F.colorLightId)?.isOn == false)
    }

    @Test func roomOffSparesTheChargerPlug() async throws {
        settings.value.hue.chargerPlugId = F.whiteLightId
        let service = try await startConnected()
        defer { service.stop() }
        let event = #"[{"type":"update","data":[{"id":"\#(F.whiteLightId)","type":"light","on":{"on":true}}]}]"#
        transport.emit("data: " + event + "\n\n")
        try #require(await waitUntil { service.light(F.whiteLightId)?.isOn == true })
        #expect(service.isRoomOn(F.roomId))
        try await service.setRoom(F.roomId, LightPatch(on: false))
        #expect(transport.puts.map(\.path) == ["/clip/v2/resource/light/\(F.colorLightId)"])
        #expect(service.light(F.whiteLightId)?.isOn == true)
        #expect(service.light(F.colorLightId)?.isOn == false)
        #expect(!service.isRoomOn(F.roomId))
    }

    @Test func roomOnStillUsesTheGroupWithTheCharger() async throws {
        settings.value.hue.chargerPlugId = F.colorLightId
        let service = try await startConnected()
        defer { service.stop() }
        #expect(!service.isRoomOn(F.roomId))
        try await service.setRoom(F.roomId, LightPatch(on: true))
        #expect(transport.puts.map(\.path) == ["/clip/v2/resource/grouped_light/\(F.roomGroupId)"])
        #expect(service.isRoomOn(F.roomId))
    }

    @Test func roomOnLeavesAnOffChargerPlugOff() async throws {
        settings.value.hue.chargerPlugId = F.whiteLightId
        let service = try await startConnected()
        defer { service.stop() }
        #expect(service.light(F.whiteLightId)?.isOn == false)
        try await service.setRoom(F.roomId, LightPatch(on: true))
        #expect(transport.puts.map(\.path) == ["/clip/v2/resource/light/\(F.colorLightId)"])
        #expect(service.light(F.whiteLightId)?.isOn == false)
    }

    @Test func chargerAloneLeavesNothingToTurnOff() async throws {
        settings.value.hue.chargerPlugId = F.orphanLightId
        let service = try await startConnected()
        defer { service.stop() }
        #expect(service.hasLightsToTurnOff)
        try await service.setRoom(F.roomId, LightPatch(on: false))
        #expect(!service.hasLightsToTurnOff)
        #expect(service.light(F.orphanLightId)?.isOn == true)
    }

    @Test func allOffFailureRestoresTheDisplay() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        transport.setFailingPuts(true)
        await #expect(throws: HueError.lightsDidNotRespond) { try await service.allOff() }
        #expect(service.light(F.colorLightId)?.isOn == true)
        #expect(service.light(F.orphanLightId)?.isOn == true)
        #expect(service.lastError == "Les lampes n'ont pas répondu.")
    }

    @Test func sceneRecallShowsTheSceneState() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.activateScene(F.sceneId)
        #expect(transport.puts.last?.path == "/clip/v2/resource/scene/\(F.sceneId)")
        #expect(transport.puts.last?.body == ["recall": ["action": "active"]])
        #expect(service.light(F.whiteLightId)?.isOn == true)
        #expect(service.light(F.whiteLightId)?.mirek == 400)
        await #expect(throws: HueError.sceneNotFound) { try await service.activateScene("disco") }
    }

    @Test func effectsOnlyWhenAnnounced() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.playEffect(.candle, on: F.colorLightId)
        #expect(transport.puts.last?.body == ["effects": ["effect": "candle"]])
        #expect(service.light(F.colorLightId)?.activeEffect == .candle)
        let stop = Task { try await service.stopEffect(on: F.colorLightId) }
        await advance(0.2)
        try await stop.value
        #expect(transport.puts.last?.body == ["effects": ["effect": "no_effect"]])
        await #expect(throws: HueError.effectUnsupported) { try await service.playEffect(.fire, on: F.whiteLightId) }
        let blink = Task { try await service.blink(F.whiteLightId) }
        await advance(0.2)
        try await blink.value
        #expect(transport.puts.last?.body == ["alert": ["action": "breathe"]])
    }

    @Test func snapshotAndRestore() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        let snapshot = service.snapshot([F.colorLightId, F.whiteLightId])
        #expect(snapshot.states.count == 2)
        transport.emit(#"data: [{"type":"update","data":[{"id":"\#(F.colorLightId)","type":"light","on":{"on":false}}]}]"# + "\n\n")
        #expect(await waitUntil { service.light(F.colorLightId)?.isOn == false })
        let restore = Task { try await service.restore(snapshot) }
        await advance(0.5)
        try await restore.value
        let bodies = transport.puts.map(\.body)
        #expect(bodies.contains(["on": ["on": true], "dimming": ["brightness": 70], "color": ["xy": ["x": 0.64, "y": 0.33]]]))
        #expect(bodies.contains(["on": ["on": false]]))
        #expect(service.light(F.colorLightId)?.isOn == true)
    }

    @Test func restoreBringsBackTheEffect() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.playEffect(.candle, on: F.colorLightId)
        let snapshot = service.snapshot([F.colorLightId])
        #expect(snapshot.states.first?.activeEffect == .candle)
        let stop = Task { try await service.stopEffect(on: F.colorLightId) }
        await advance(0.2)
        try await stop.value
        #expect(service.light(F.colorLightId)?.activeEffect == nil)
        let restore = Task { try await service.restore(snapshot) }
        await advance(0.5)
        try await restore.value
        #expect(transport.puts.last?.body == ["effects": ["effect": "candle"]])
        #expect(service.light(F.colorLightId)?.activeEffect == .candle)
    }

    @Test func restoreStopsAnEffectStartedSince() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        let snapshot = service.snapshot([F.colorLightId])
        try await service.playEffect(.fire, on: F.colorLightId)
        let restore = Task { try await service.restore(snapshot) }
        await advance(0.5)
        try await restore.value
        #expect(transport.puts.last?.body == ["effects": ["effect": "no_effect"]])
        #expect(service.light(F.colorLightId)?.activeEffect == nil)
    }

    @Test func unreachableBridgeShowsABannerThenRecovers() async throws {
        transport.setOffline(true)
        let service = makeService()
        defer { service.stop() }
        await service.start()
        #expect(await waitUntil { if case .unreachable = service.connection { true } else { false } })
        #expect(service.connection == .unreachable("Pont Hue injoignable. Nouvelle tentative automatique."))
        transport.setOffline(false)
        await advance(1.2, step: 0.2)
        #expect(await waitUntil { service.connection == .connected })
        #expect(service.lights.count == 3)
    }

    @Test func foregroundRestartSkipsTheBackoff() async throws {
        transport.setOffline(true)
        let service = makeService()
        defer { service.stop() }
        await service.start()
        #expect(await waitUntil { if case .unreachable = service.connection { true } else { false } })
        transport.setOffline(false)
        await service.start()
        #expect(await waitUntil { service.connection == .connected })
    }

    @Test func certificateMismatchIsExplained() async throws {
        transport.setCertificateRejected(true)
        let service = makeService()
        defer { service.stop() }
        await service.start()
        #expect(await waitUntil { service.connection == .unreachable(HueError.certificateMismatch.localizedDescription) })
    }

    @Test func revokedKeyAsksToPairAgain() async throws {
        transport.setResponse("/clip/v2/resource/light", status: 403, body: #"{"errors":[{"description":"unauthorized user"}],"data":[]}"#)
        let service = makeService()
        defer { service.stop() }
        await service.start()
        #expect(await waitUntil { service.connection == .unreachable(HueError.keyRejected.localizedDescription) })
    }

    @Test func droppedStreamReopensAfterARead() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        clock.advance(by: 10)
        transport.closeStreams()
        await advance(1.2, step: 0.2)
        #expect(await waitUntil { transport.openStreams == 2 })
        #expect(service.connection == .connected)
    }

    // MARK: Accueil

    @Test func allOnRelightsRoomsThroughTheirGroup() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.allOff()
        #expect(HueHomeRules.allSwitch(lights: service.lights, rooms: service.rooms, chargerId: service.chargerPlugId) == .allOn)
        // Deux groupes différents partent à 150 ms d'écart (`HueCadence.group`) : l'horloge doit avancer.
        let task = Task { try await service.allOn() }
        await advance(0.5)
        try await task.value
        let put = try #require(transport.puts.last)
        #expect(put.path == "/clip/v2/resource/grouped_light/\(F.roomGroupId)")
        #expect(put.body == ["on": ["on": true]])
        #expect(service.light(F.colorLightId)?.isOn == true)
        #expect(HueHomeRules.allSwitch(lights: service.lights, rooms: service.rooms, chargerId: service.chargerPlugId) == .allOff)
    }

    /// « Tout allumer » part lampe par lampe (le Salon tient la prise du chargeur) ; la lampe attend son tour
    /// derrière une autre commande quand la tuile est éteinte. L'allumage en attente est retiré : la pièce reste éteinte.
    @Test func aRoomTurnedOffWhileAllOnWaitsStaysOff() async throws {
        settings.value.hue.chargerPlugId = F.whiteLightId
        let service = try await startConnected()
        defer { service.stop() }
        try await service.allOff()
        try await service.setLight(F.orphanLightId, LightPatch(on: false))
        let allOn = Task { try await service.allOn() }
        await letTasksRun()
        #expect(service.light(F.colorLightId)?.isOn == true)
        let tile = Task { try await service.setRoom(F.roomId, LightPatch(on: false)) }
        await advance(1.2)
        try await allOn.value
        try await tile.value
        #expect(service.light(F.colorLightId)?.isOn == false)
        #expect(!transport.puts.contains { $0.path == "/clip/v2/resource/light/\(F.colorLightId)" })
        #expect(transport.puts.last?.path == "/clip/v2/resource/grouped_light/\(F.roomGroupId)")
        #expect(service.lastError == nil)
    }

    /// « Tout allumer » part lampe par lampe (le Salon tient la prise du chargeur, le Bureau) et attend son tour ;
    /// « Soirée » demandée entre-temps part après l'allumage du Lampadaire, qu'elle ne règle pas et ne retire donc
    /// pas, puis la prise, que la scène allume, reçoit aussitôt son état d'avant.
    @Test func aSceneRequestedWhileAllOnWaitsWins() async throws {
        settings.value.hue.chargerPlugId = F.whiteLightId
        let service = try await startConnected()
        defer { service.stop() }
        try await service.allOff()
        try await service.setLight(F.orphanLightId, LightPatch(on: false))
        let allOn = Task { try await service.allOn() }
        await letTasksRun()
        let scene = Task { try await service.activateScene(F.sceneId) }
        await advance(1.2)
        try await allOn.value
        #expect(try await scene.value)
        let paths = transport.puts.map(\.path)
        let lampadaire = try #require(paths.firstIndex(of: "/clip/v2/resource/light/\(F.colorLightId)"))
        let recall = try #require(paths.firstIndex(of: "/clip/v2/resource/scene/\(F.sceneId)"))
        #expect(lampadaire < recall)
        let plugPath = "/clip/v2/resource/light/\(F.whiteLightId)"
        let restore = try #require(paths.lastIndex(of: plugPath))
        #expect(recall < restore)
        #expect(transport.puts[restore].body == ["on": ["on": false]])
        #expect(service.light(F.colorLightId)?.isOn == true)
        #expect(service.light(F.whiteLightId)?.isOn == false)
    }

    /// « Tout éteindre » juste après l'allumage d'une pièce qui attend son tour : le plan part de l'état affiché,
    /// la pièce s'éteint.
    @Test func allOffRightAfterARoomTurnsOnTurnsItOff() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.allOff()
        let on = Task { try await service.setRoom(F.roomId, LightPatch(on: true)) }
        await letTasksRun()
        #expect(service.light(F.colorLightId)?.isOn == true)
        let off = Task { try await service.allOff() }
        await advance(1.2)
        try await on.value
        try await off.value
        #expect(service.light(F.colorLightId)?.isOn == false)
        #expect(transport.puts.last?.body == ["on": ["on": false]])
    }

    // MARK: Le dernier geste sur une pièce gagne

    /// Salon allumé, éteint 0,2 s après (l'extinction attend sa seconde), puis scène « Soirée », qui ne règle que le
    /// Bureau : l'extinction n'est pas retirée (révision « Finitions Hue »), la scène part la dernière. Le
    /// Lampadaire finit éteint, son dernier geste ; le Bureau dans la scène.
    @Test func aSceneAfterAPendingRoomCommandWins() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.setRoom(F.roomId, LightPatch(on: true))
        await advance(0.2)
        let off = Task { try await service.setRoom(F.roomId, LightPatch(on: false)) }
        await advance(0.2)
        let scene = Task { try await service.activateScene(F.sceneId) }
        await advance(2.5)
        try await off.value
        #expect(try await scene.value)
        let group = "/clip/v2/resource/grouped_light/\(F.roomGroupId)"
        #expect(transport.puts.map(\.path) == [group, group, "/clip/v2/resource/scene/\(F.sceneId)"])
        #expect(service.light(F.whiteLightId)?.isOn == true)
        #expect(service.light(F.colorLightId)?.isOn == false)
        #expect(service.lastError == nil)
    }

    /// Scène, la même redemandée (elle attend sa seconde), puis tuile éteinte : l'extinction remplace la scène en
    /// attente et la pièce finit éteinte.
    @Test func aRoomCommandAfterAPendingSceneWins() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.activateScene(F.sceneId)
        await advance(0.2)
        let again = Task { try await service.activateScene(F.sceneId) }
        await advance(0.2)
        let off = Task { try await service.setRoom(F.roomId, LightPatch(on: false)) }
        await advance(1.2)
        // Remplacée par l'extinction avant de partir : l'appelant le sait et efface sa marque.
        #expect(try await again.value == false)
        try await off.value
        #expect(transport.puts.map(\.path) == ["/clip/v2/resource/scene/\(F.sceneId)", "/clip/v2/resource/grouped_light/\(F.roomGroupId)"])
        #expect(transport.puts.last?.body == ["on": ["on": false]])
        #expect(service.lights(in: F.roomId).allSatisfy { !$0.isOn })
        #expect(service.lastError == nil)
    }

    /// Lampe réglée depuis le Plan pendant que l'extinction de sa pièce attend : elle part après la pièce et finit
    /// dans l'état demandé en dernier.
    @Test func aPlanLampAfterAPendingRoomCommandEndsAsAskedLast() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.setRoom(F.roomId, LightPatch(on: true))
        await advance(0.2)
        let off = Task { try await service.setRoom(F.roomId, LightPatch(on: false)) }
        await advance(0.2)
        let lamp = Task { try await service.setLight(F.colorLightId, LightPatch(on: true, brightness: 30)) }
        await letTasksRun()
        #expect(service.light(F.colorLightId)?.isOn == true)
        await advance(1.5)
        try await off.value
        try await lamp.value
        let group = "/clip/v2/resource/grouped_light/\(F.roomGroupId)"
        #expect(transport.puts.map(\.path) == [group, group, "/clip/v2/resource/light/\(F.colorLightId)"])
        #expect(service.light(F.colorLightId)?.isOn == true)
        #expect(service.light(F.colorLightId)?.brightness == 30)
        #expect(service.light(F.whiteLightId)?.isOn == false)
    }

    /// La commande de la règle de charge sur la prise n'est jamais retirée par une scène ou une commande de pièce.
    @Test func theChargerPlugCommandIsNeverDropped() async throws {
        settings.value.hue.chargerPlugId = F.whiteLightId
        let service = try await startConnected()
        defer { service.stop() }
        let plugPath = "/clip/v2/resource/light/\(F.whiteLightId)"

        try await service.setLight(F.orphanLightId, LightPatch(on: false))
        let plugOn = Task { try await service.setLight(F.whiteLightId, LightPatch(on: true)) }
        await letTasksRun()
        let scene = Task { try await service.activateScene(F.sceneId) }
        await advance(1.5)
        try await plugOn.value
        #expect(try await scene.value)
        #expect(transport.puts.contains { $0.path == plugPath && $0.body == ["on": ["on": true]] })
        #expect(service.light(F.whiteLightId)?.isOn == true)

        try await service.setLight(F.orphanLightId, LightPatch(on: true))
        let plugOff = Task { try await service.setLight(F.whiteLightId, LightPatch(on: false)) }
        await letTasksRun()
        let room = Task { try await service.setRoom(F.roomId, LightPatch(brightness: 40)) }
        await advance(1.5)
        try await plugOff.value
        try await room.value
        #expect(transport.puts.last { $0.path == plugPath }?.body == ["on": ["on": false]])
        #expect(service.light(F.whiteLightId)?.isOn == false)
        #expect(service.lastError == nil)
    }

    /// Une scène qui bascule la prise du chargeur la laisse dans l'état voulu par la règle de charge : la prise
    /// reçoit cet état juste après la scène.
    @Test func aSceneLeavesTheChargerPlugAsTheChargeRuleWants() async throws {
        settings.value.hue.chargerPlugId = F.whiteLightId
        let service = try await startConnected()
        defer { service.stop() }
        #expect(service.light(F.whiteLightId)?.isOn == false)
        let scene = Task { try await service.activateScene(F.sceneId) }
        await advance(0.5)
        #expect(try await scene.value)
        let plugPath = "/clip/v2/resource/light/\(F.whiteLightId)"
        #expect(transport.puts.map(\.path) == ["/clip/v2/resource/scene/\(F.sceneId)", plugPath])
        #expect(transport.puts.last?.body == ["on": ["on": false]])
        #expect(service.light(F.whiteLightId)?.isOn == false)
        #expect(service.lastError == nil)
    }

    /// Scène, la même redemandée (elle attend sa seconde), puis luminosité de la pièce : la scène n'est pas retirée,
    /// elle part puis la luminosité s'applique par-dessus.
    @Test func aRoomBrightnessAfterAPendingSceneKeepsTheScene() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.activateScene(F.sceneId)
        await advance(0.4)
        let again = Task { try await service.activateScene(F.sceneId) }
        await advance(0.3)
        let dim = Task { try await service.setRoom(F.roomId, LightPatch(brightness: 40)) }
        await advance(2.5)
        #expect(try await again.value)
        try await dim.value
        let scene = "/clip/v2/resource/scene/\(F.sceneId)"
        #expect(transport.puts.map(\.path) == [scene, scene, "/clip/v2/resource/grouped_light/\(F.roomGroupId)"])
        #expect(transport.puts.last?.body == ["dimming": ["brightness": 40]])
        #expect(service.light(F.whiteLightId)?.mirek == 400)
        #expect(service.light(F.whiteLightId)?.brightness == 40)
    }

    /// « Tout allumer » pendant qu'une scène attend : la scène part, puis l'allumage.
    @Test func allOnAfterAPendingSceneKeepsTheScene() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        try await service.allOff()
        await advance(1.2)
        try await service.activateScene(F.sceneId)
        await advance(0.4)
        let again = Task { try await service.activateScene(F.sceneId) }
        await advance(0.3)
        let allOn = Task { try await service.allOn() }
        await advance(2.5)
        #expect(try await again.value)
        try await allOn.value
        let scene = "/clip/v2/resource/scene/\(F.sceneId)"
        let paths = transport.puts.map(\.path)
        #expect(paths.filter { $0 == scene }.count == 2)
        let salon = ["/clip/v2/resource/grouped_light/\(F.roomGroupId)", "/clip/v2/resource/light/\(F.colorLightId)"]
        let lastScene = try #require(paths.lastIndex(of: scene))
        let lastSalon = try #require(paths.lastIndex { salon.contains($0) })
        #expect(lastScene < lastSalon)
        #expect(service.light(F.colorLightId)?.isOn == true)
        #expect(service.light(F.whiteLightId)?.mirek == 400)
    }

    /// Couleur d'une lampe du Plan en attente, puis luminosité de sa pièce : la couleur n'est pas retirée, elle part
    /// avant la pièce et la lampe garde les deux.
    @Test func aPendingLampColorSurvivesARoomBrightness() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        let before = service.light(F.colorLightId)?.colorHex
        try await service.setLight(F.orphanLightId, LightPatch(on: false))
        let color = Task { try await service.setLight(F.colorLightId, LightPatch(colorHex: "#5AA9FF")) }
        await letTasksRun()
        let dim = Task { try await service.setRoom(F.roomId, LightPatch(brightness: 40)) }
        await advance(1.5)
        try await color.value
        try await dim.value
        let paths = transport.puts.map(\.path)
        #expect(paths == ["/clip/v2/resource/light/\(F.orphanLightId)", "/clip/v2/resource/light/\(F.colorLightId)",
                          "/clip/v2/resource/grouped_light/\(F.roomGroupId)"])
        #expect(service.light(F.colorLightId)?.colorHex != before)
        #expect(service.light(F.colorLightId)?.brightness == 40)
    }

    @Test func aFailedGestureShowsItsMessage() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        transport.setFailingPuts(true)
        await service.perform("Pièce") { try await service.setRoom(F.roomId, LightPatch(on: false)) }.value
        #expect(service.lastError == "Les lampes n'ont pas répondu.")
        #expect(service.tileState(F.roomId) == .partial(lit: 1, total: 2))
    }

    @Test func aGestureBeforePairingSaysSo() async {
        let service = makeService(paired: false)
        await service.start()
        await service.perform("Tout éteindre") { try await service.allOff() }.value
        #expect(service.lastError == "Hue n'est pas encore relié.")
        #expect(transport.puts.isEmpty)
    }

    @Test func aRoomWithoutGroupIsCommandedLampByLamp() async throws {
        let room = #"{"errors":[],"data":[{"id":"\#(F.roomId)","metadata":{"name":"Salon"},"children":[{"rid":"\#(F.colorDeviceId)","rtype":"device"}],"type":"room"}]}"#
        transport.setResponse("/clip/v2/resource/room", status: 200, body: room)
        let service = try await startConnected()
        defer { service.stop() }
        #expect(service.room(F.roomId)?.groupedLightId == nil)
        try await service.setRoom(F.roomId, LightPatch(on: false))
        #expect(transport.puts.map(\.path) == ["/clip/v2/resource/light/\(F.colorLightId)"])
        #expect(service.tileState(F.roomId) == .off)
    }

    @Test func aChangeMadeInTheHueAppReachesTheTile() async throws {
        let service = try await startConnected()
        defer { service.stop() }
        #expect(service.tileState(F.roomId) == .partial(lit: 1, total: 2))
        // L'app Hue éteint la pièce : le pont annonce le groupe et chacune de ses lampes.
        let off = #"[{"type":"update","data":[{"id":"\#(F.roomGroupId)","type":"grouped_light","on":{"on":false}},{"id":"\#(F.colorLightId)","type":"light","on":{"on":false}}]}]"#
        transport.emit("data: " + off + "\n\n")
        #expect(await waitUntil { service.tileState(F.roomId) == .off })
        #expect(HueHomeRules.allSwitch(lights: service.lights, rooms: service.rooms, chargerId: F.orphanLightId) == .allOn)
        let on = #"[{"type":"update","data":[{"id":"\#(F.colorLightId)","type":"light","on":{"on":true},"dimming":{"brightness":20.0}}]}]"#
        transport.emit("data: " + on + "\n\n")
        #expect(await waitUntil { service.tileState(F.roomId) == .partial(lit: 1, total: 2) })
        #expect(service.light(F.colorLightId)?.brightness == 20)
    }

    // MARK: Appairage

    @Test func pairingWaitsForTheButtonThenStoresTheKey() async throws {
        let service = makeService(paired: false)
        defer { service.stop() }
        transport.queuePairing([
            #"[{"error":{"type":101,"description":"link button not pressed"}}]"#,
            #"[{"success":{"username":"nouvelle-cle","clientkey":"CLIENT"}}]"#,
        ])
        let pairing = Task { try await service.pair(host: " 192.168.1.20 ") }
        await advance(2.5, step: 0.25)
        try await pairing.value
        #expect(secrets.string(for: .hueApplicationKey) == "nouvelle-cle")
        #expect(secrets.string(for: .hueClientKey) == "CLIENT")
        #expect(secrets.string(for: .hueCertificateFingerprint) == transport.fingerprint)
        #expect(settings.value.hue.bridgeHost == "192.168.1.20")
        let request = try #require(transport.sent.first { $0.path == "/api" })
        #expect(request.method == "POST")
        #expect(request.body == ["devicetype": "totem#ipad", "generateclientkey": true])
        #expect(await waitUntil { service.connection == .connected })
    }

    @Test func pairingGivesUpAfterThirtySeconds() async throws {
        let service = makeService(paired: false)
        let pairing = Task { try await service.pair(host: "192.168.1.20") }
        await advance(32, step: 0.5)
        await #expect(throws: HueError.pairingButtonNotPressed) { try await pairing.value }
        #expect(secrets.string(for: .hueApplicationKey) == nil)
    }

    @Test func pairingRejectsBadHostsAndSilentBridges() async {
        let service = makeService(paired: false)
        await #expect(throws: HueError.invalidHost) { try await service.pair(host: "pont du salon") }
        transport.setOffline(true)
        await #expect(throws: HueError.bridgeUnreachable) { try await service.pair(host: "192.168.1.21") }
    }

    @Test func unpairForgetsKeyAndFingerprint() async throws {
        let service = try await startConnected()
        service.unpair()
        #expect(service.connection == .notConfigured)
        #expect(service.lights.isEmpty)
        #expect(secrets.string(for: .hueApplicationKey) == nil)
        #expect(secrets.string(for: .hueCertificateFingerprint) == nil)
        #expect(transport.pinned == nil)
    }

    @Test func discoveryIsDelegated() async {
        let service = makeService(paired: false)
        #expect(await service.discoverBridges().map(\.host) == ["192.168.1.20"])
    }
}

@MainActor
struct DemoHueServiceTests {
    @Test func usesTheRealColorRules() async throws {
        let demo = DemoHueService()
        try await demo.setLight("demo-table", LightPatch(mirek: 250))
        #expect(demo.light("demo-table")?.colorHex == HueColor.mirekToHex(250))
        await #expect(throws: HueError.colorUnsupported) { try await demo.setLight("demo-prise-chargeur", LightPatch(colorHex: "#FF0000")) }
        await #expect(throws: HueError.effectUnsupported) { try await demo.playEffect(.fire, on: "demo-buffet") }
        try await demo.playEffect(.candle, on: "demo-lampadaire")
        #expect(demo.light("demo-lampadaire")?.activeEffect == .candle)
        try await demo.stopEffect(on: "demo-lampadaire")
        #expect(demo.light("demo-lampadaire")?.activeEffect == nil)
    }

    @Test func roomCommandSkipsWhatALampCannotDo() async throws {
        let demo = DemoHueService()
        try await demo.setRoom("demo-bureau-piece", LightPatch(on: true, brightness: 30, colorHex: "#5AA9FF"))
        #expect(demo.light("demo-prise-chargeur")?.colorHex == nil)
        #expect(demo.light("demo-prise-chargeur")?.brightness == 100)
        #expect(demo.light("demo-lampe-bureau")?.colorHex == "#5AA9FF")
    }

    @Test func roomOffSparesTheChargerChosenInSettings() async throws {
        let settings = SettingsStore(store: InMemoryLocalStore())
        let demo = DemoHueService(settings: settings)
        #expect(demo.chargerPlugId == "demo-prise-chargeur")
        try await demo.setRoom("demo-bureau-piece", LightPatch(on: true))
        try await demo.setRoom("demo-bureau-piece", LightPatch(on: false))
        #expect(demo.light("demo-prise-chargeur")?.isOn == true)
        #expect(demo.light("demo-lampe-bureau")?.isOn == false)
        #expect(!demo.isRoomOn("demo-bureau-piece"))

        settings.value.hue.chargerPlugId = "demo-lampe-bureau"
        try await demo.setRoom("demo-bureau-piece", LightPatch(on: true))
        #expect(demo.light("demo-lampe-bureau")?.isOn == false)
        try await demo.setLight("demo-lampe-bureau", LightPatch(on: true))
        try await demo.allOff()
        #expect(demo.light("demo-lampe-bureau")?.isOn == true)
        #expect(demo.light("demo-prise-chargeur")?.isOn == false)
        #expect(!demo.hasLightsToTurnOff)
    }

    @Test func restoreBringsBackTheEffect() async throws {
        let demo = DemoHueService()
        try await demo.playEffect(.candle, on: "demo-lampadaire")
        let snapshot = demo.snapshot(["demo-lampadaire"])
        try await demo.stopEffect(on: "demo-lampadaire")
        try await demo.restore(snapshot)
        #expect(demo.light("demo-lampadaire")?.activeEffect == .candle)
    }

    @Test func oldSnapshotsStillDecode() throws {
        let old = #"{"lightId":"a","isOn":true,"brightness":40,"mirek":300}"#
        let state = try JSONDecoder().decode(LightState.self, from: Data(old.utf8))
        #expect(state == LightState(lightId: "a", isOn: true, brightness: 40, colorHex: nil, mirek: 300))
        let unknown = #"{"lightId":"a","isOn":true,"brightness":40,"activeEffect":"disco"}"#
        #expect(try JSONDecoder().decode(LightState.self, from: Data(unknown.utf8)).activeEffect == nil)
    }

    @Test func twoInstancesAreIsolated() async throws {
        let first = DemoHueService()
        let second = DemoHueService()
        try await first.allOff()
        #expect(second.light("demo-lampadaire")?.isOn == true)
    }
}
