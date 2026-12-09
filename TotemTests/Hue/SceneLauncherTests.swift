import Foundation
import Testing
@testable import Totem

@MainActor
struct SceneLauncherTests {
    private let demo = DemoHueService()
    private let clock = GateClock()

    private func scene(_ id: HueScene.ID) throws -> HueScene {
        try #require(demo.scenes.first { $0.id == id })
    }

    /// Laisse la scène passer, puis attend que le lanceur patiente avant de relever l'état.
    private func waitForSettle() async {
        for _ in 0..<1_000 where clock.sleepers == 0 {
            await Task.yield()
        }
        #expect(clock.sleepers > 0)
    }

    @Test func aSceneIsMarkedRightAwayThenSettled() async throws {
        let launcher = SceneLauncher(scope: .perRoom)
        let soiree = try scene("demo-soiree")
        let settle = launcher.activate(soiree, hue: demo, clock: clock)
        #expect(launcher.marks["demo-salon"]?.sceneId == "demo-soiree")
        await waitForSettle()
        clock.release()
        await settle.value
        #expect(launcher.marks["demo-salon"]?.states != nil)
        #expect(launcher.isActive(soiree, lights: demo.lights, chargerId: demo.chargerPlugId))
    }

    @Test func aSupersededSceneLosesItsMark() async throws {
        let hue = SupersededHue(demo)
        let launcher = SceneLauncher(scope: .perRoom)
        let settle = launcher.activate(try scene("demo-soiree"), hue: hue, clock: clock)
        await settle.value
        #expect(launcher.marks["demo-salon"] == nil)
        #expect(clock.sleepers == 0)
    }

    @Test func aFailedSceneLosesItsMark() async throws {
        let launcher = SceneLauncher(scope: .perRoom)
        let ghost = HueScene(id: "inconnue", name: "Fantôme", roomId: "demo-salon", roomName: "Salon")
        await launcher.activate(ghost, hue: demo, clock: clock).value
        #expect(launcher.marks["demo-salon"] == nil)
    }

    /// Scène partie, puis pièce éteinte avant le relevé : la marque relevée, tout éteint, ne s'allume jamais, ni
    /// maintenant ni quand la pièce se rallume.
    @Test func turningTheRoomOffBeforeItSettlesShowsNoMark() async throws {
        let launcher = SceneLauncher(scope: .perRoom)
        let soiree = try scene("demo-soiree")
        let settle = launcher.activate(soiree, hue: demo, clock: clock)
        await waitForSettle()
        try await demo.setRoom("demo-salon", LightPatch(on: false))
        clock.release()
        await settle.value
        #expect(!launcher.isActive(soiree, lights: demo.lights, chargerId: demo.chargerPlugId))
        try await demo.setRoom("demo-salon", LightPatch(on: true))
        #expect(!launcher.isActive(soiree, lights: demo.lights, chargerId: demo.chargerPlugId))
    }

    /// Une scène qui éteint toute sa pièce n'est jamais marquée une fois posée.
    @Test func aSceneThatTurnsEverythingOffIsNotMarkedOnceSettled() async throws {
        let launcher = SceneLauncher(scope: .perRoom)
        let soiree = try scene("demo-soiree")
        try await demo.setRoom("demo-salon", LightPatch(on: false))
        let settle = launcher.activate(soiree, hue: OffSceneHue(demo), clock: clock)
        await waitForSettle()
        clock.release()
        await settle.value
        #expect(!launcher.isActive(soiree, lights: demo.lights, chargerId: demo.chargerPlugId))
    }

    @Test func twoRoomsKeepTheirOwnMark() async throws {
        let launcher = SceneLauncher(scope: .perRoom)
        let soiree = launcher.activate(try scene("demo-soiree"), hue: demo, clock: clock)
        let nuit = launcher.activate(try scene("demo-nuit"), hue: SupersededHue(demo), clock: clock)
        await nuit.value
        await waitForSettle()
        clock.release()
        await soiree.value
        #expect(launcher.marks["demo-salon"]?.sceneId == "demo-soiree")
        #expect(launcher.marks["demo-chambre"] == nil)
    }

    @Test func homeModesFromTwoRoomsShareOneMark() async throws {
        let launcher = SceneLauncher(scope: .page)
        let soiree = launcher.activate(try scene("demo-soiree"), hue: demo, clock: clock)
        let nuit = launcher.activate(try scene("demo-nuit"), hue: demo, clock: clock)
        await soiree.value
        await waitForSettle()
        clock.release()
        await nuit.value
        #expect(launcher.marks.count == 1)
        #expect(launcher.marks.values.first?.sceneId == "demo-nuit")
        #expect(!launcher.isActive(try scene("demo-soiree"), lights: demo.lights, chargerId: demo.chargerPlugId))
    }

    @Test func onlyTheLastLaunchInARoomCounts() async throws {
        let launcher = SceneLauncher(scope: .perRoom)
        let first = launcher.activate(try scene("demo-soiree"), hue: demo, clock: clock)
        let second = launcher.activate(try scene("demo-cinema"), hue: demo, clock: clock)
        // Le premier lancement, dépassé, n'attend rien ni ne touche à la marque du second.
        await first.value
        await waitForSettle()
        #expect(clock.sleepers == 1)
        clock.release()
        await second.value
        #expect(launcher.marks["demo-salon"]?.sceneId == "demo-cinema")
        #expect(launcher.marks["demo-salon"]?.states != nil)
    }
}

/// Horloge dont les attentes restent suspendues jusqu'à `release()`.
private final class GateClock: AppClock, @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [CheckedContinuation<Void, Never>] = []

    var now: Date { Date(timeIntervalSince1970: 0) }
    var sleepers: Int { lock.withLock { waiting.count } }

    func sleep(for duration: Duration) async throws {
        await withCheckedContinuation { continuation in
            lock.withLock { waiting.append(continuation) }
        }
    }

    func release() {
        let released = lock.withLock {
            defer { waiting = [] }
            return waiting
        }
        released.forEach { $0.resume() }
    }
}

/// Hue de démo dont chaque scène est remplacée dans la file avant de partir.
@MainActor
@Observable
private final class SupersededHue: HueService {
    let base: DemoHueService

    init(_ base: DemoHueService) {
        self.base = base
    }

    var mode: ServiceMode { base.mode }
    var health: ServiceHealth { base.health }
    var connection: HueConnection { base.connection }
    var lights: [Light] { base.lights }
    var rooms: [Room] { base.rooms }
    var zones: [Zone] { base.zones }
    var scenes: [HueScene] { base.scenes }
    var lastError: String? { base.lastError }
    var chargerPlugId: Light.ID? { base.chargerPlugId }

    func start() async {}
    func stop() {}
    func setLight(_ id: Light.ID, _ patch: LightPatch) async throws { try await base.setLight(id, patch) }
    func setRoom(_ id: Room.ID, _ patch: LightPatch) async throws { try await base.setRoom(id, patch) }
    func allOff() async throws { try await base.allOff() }
    func activateScene(_ id: HueScene.ID) async throws -> Bool { false }
    func playEffect(_ effect: LightEffect, on lightId: Light.ID) async throws {}
    func stopEffect(on lightId: Light.ID) async throws {}
    func blink(_ lightId: Light.ID) async throws {}
    func snapshot(_ lightIds: [Light.ID]) -> LightSnapshot { base.snapshot(lightIds) }
    func restore(_ snapshot: LightSnapshot) async throws {}
    func discoverBridges() async -> [BridgeCandidate] { [] }
    func pair(host: String) async throws {}
    func unpair() {}
}

/// Hue de démo dont chaque scène part mais laisse tout éteint.
@MainActor
@Observable
private final class OffSceneHue: HueService {
    let base: DemoHueService

    init(_ base: DemoHueService) {
        self.base = base
    }

    var mode: ServiceMode { base.mode }
    var health: ServiceHealth { base.health }
    var connection: HueConnection { base.connection }
    var lights: [Light] { base.lights }
    var rooms: [Room] { base.rooms }
    var zones: [Zone] { base.zones }
    var scenes: [HueScene] { base.scenes }
    var lastError: String? { base.lastError }
    var chargerPlugId: Light.ID? { base.chargerPlugId }

    func start() async {}
    func stop() {}
    func setLight(_ id: Light.ID, _ patch: LightPatch) async throws { try await base.setLight(id, patch) }
    func setRoom(_ id: Room.ID, _ patch: LightPatch) async throws { try await base.setRoom(id, patch) }
    func allOff() async throws { try await base.allOff() }
    func activateScene(_ id: HueScene.ID) async throws -> Bool { true }
    func playEffect(_ effect: LightEffect, on lightId: Light.ID) async throws {}
    func stopEffect(on lightId: Light.ID) async throws {}
    func blink(_ lightId: Light.ID) async throws {}
    func snapshot(_ lightIds: [Light.ID]) -> LightSnapshot { base.snapshot(lightIds) }
    func restore(_ snapshot: LightSnapshot) async throws {}
    func discoverBridges() async -> [BridgeCandidate] { [] }
    func pair(host: String) async throws {}
    func unpair() {}
}
