import Foundation
import Testing
@testable import Totem

struct FireplaceRulesTests {
    func light(_ id: String, room: String = "salon", color: Bool = true, temperature: Bool = true, dimming: Bool = true,
               reachable: Bool = true, effects: [LightEffect] = []) -> Light {
        Light(id: id, name: id, roomId: room, roomName: nil, isOn: false, brightness: 50, colorHex: nil, mirek: nil,
              supportsColor: color, supportsTemperature: temperature, supportsDimming: dimming, isReachable: reachable,
              effects: effects)
    }

    let salon = Room(id: "salon", name: "Salon")

    @Test func roomPrefersTheChoiceThenTheLivingRoom() {
        let rooms = [Room(id: "a", name: "Chambre"), Room(id: "b", name: "SALON"), Room(id: "c", name: "Bureau")]
        #expect(FireplaceRules.room(preferredId: "c", rooms: rooms)?.id == "c")
        #expect(FireplaceRules.room(preferredId: "disparue", rooms: rooms)?.id == "b")
        #expect(FireplaceRules.room(preferredId: nil, rooms: [Room(id: "a", name: "Chambre")])?.id == "a")
        #expect(FireplaceRules.room(preferredId: nil, rooms: []) == nil)
    }

    @Test func effectWhenSupportedOtherwiseVeryWarmWhite() {
        let fire = FireplaceRules.action(for: light("l", effects: [.candle, .fire]), brightness: 40)
        #expect(fire == .effect(.fire, LightPatch(on: true, brightness: 40, transitionMs: FireplaceRules.transitionMs)))
        let candle = FireplaceRules.action(for: light("l", effects: [.candle, .sparkle]), brightness: 40)
        #expect(candle == .effect(.candle, LightPatch(on: true, brightness: 40, transitionMs: FireplaceRules.transitionMs)))
        #expect(FireplaceRules.action(for: light("l"), brightness: 40).patch.mirek == FireplaceRules.warmMirek)
        let colorOnly = FireplaceRules.action(for: light("l", temperature: false), brightness: 40)
        #expect(colorOnly.patch.colorHex == FireplaceRules.warmHex)
        #expect(colorOnly.patch.mirek == nil)
        let dimmable = FireplaceRules.action(for: light("l", color: false, temperature: false), brightness: 40)
        #expect(dimmable == .warm(LightPatch(on: true, brightness: 40, transitionMs: FireplaceRules.transitionMs)))
    }

    @Test func chargerPlugUnreachableLampsAndBarePlugsAreLeftAlone() {
        let lights = [
            light("lampe"),
            light("chargeur", color: false, temperature: false, dimming: false),
            light("prise", color: false, temperature: false, dimming: false),
            light("absente", reachable: false),
            light("ailleurs", room: "chambre"),
        ]
        let plan = FireplaceRules.plan(room: salon, lights: lights, chargerId: "chargeur", brightness: 140)
        #expect(plan.lightIds == ["lampe"])
        #expect(plan.steps.first?.action.patch.brightness == 100)
        // Même gradable, la prise du chargeur reste exclue.
        let dimmableCharger = FireplaceRules.plan(room: salon, lights: [light("chargeur")], chargerId: "chargeur", brightness: 50)
        #expect(dimmableCharger.steps.isEmpty)
    }

    @Test func exitRestoresUnlessAnotherModeTookTheLights() {
        #expect(FireplaceRules.exit(nextScreen: nil, isBlackout: false, isGoodNight: false) == .restore)
        #expect(FireplaceRules.exit(nextScreen: .settings, isBlackout: false, isGoodNight: false) == .restore)
        #expect(FireplaceRules.exit(nextScreen: .guest, isBlackout: false, isGoodNight: false) == .restore)
        #expect(FireplaceRules.exit(nextScreen: .goodNight, isBlackout: false, isGoodNight: false) == .release)
        #expect(FireplaceRules.exit(nextScreen: nil, isBlackout: false, isGoodNight: true) == .release)
        #expect(FireplaceRules.exit(nextScreen: nil, isBlackout: true, isGoodNight: false) == .release)
    }

    @Test func summaryCountsFlamesAndWarmLamps() {
        let plan = FireplaceRules.plan(room: salon, lights: [light("a", effects: [.fire]), light("b"), light("c")],
                                       chargerId: nil, brightness: 50)
        #expect(FireplaceRules.summary(plan) == "Salon : 1 lampe en flammes, 2 lampes en blanc chaud")
    }

    @Test func fireplaceStaysWithoutBeingTouched() {
        #expect(!HomeReturnRules.shouldReturn(now: iso("2026-12-08T21:00:00+01:00"), lastActivity: iso("2026-12-08T20:00:00+01:00"),
                                              activityCount: 1, returnedFor: nil, afterMinutes: 5,
                                              state: HomeReturnState(screen: .fireplace)))
    }
}

@MainActor
struct FireplaceSessionTests {
    struct Look: Equatable {
        var isOn: Bool
        var brightness: Int
        var colorHex: String?
        var mirek: Int?
        var effect: LightEffect?

        init(_ light: Light?) {
            isOn = light?.isOn ?? false
            brightness = light?.brightness ?? 0
            colorHex = light?.colorHex
            mirek = light?.mirek
            effect = light?.activeEffect
        }
    }

    let store = InMemoryLocalStore()
    let clock = TestClock(iso("2026-12-08T21:00:00+01:00"))

    func makeSession(room: String? = nil, brightness: Int = 30) -> (FireplaceSession, DemoHueService) {
        let settings = SettingsStore(store: InMemoryLocalStore())
        settings.value.ambiance.fireplaceRoomId = room
        settings.value.ambiance.fireplaceBrightness = brightness
        let hue = DemoHueService(settings: settings)
        return (FireplaceSession(hue: { hue }, settings: settings, store: store, clock: clock), hue)
    }

    func looks(_ hue: DemoHueService) -> [String: Look] {
        Dictionary(uniqueKeysWithValues: hue.lights.map { ($0.id, Look($0)) })
    }

    func settle(_ session: FireplaceSession) async {
        while session.phase == .starting { await Task.yield() }
    }

    @Test func burnsThenRestoresTheLivingRoom() async {
        let (session, hue) = makeSession()
        let before = looks(hue)
        await session.begin()
        #expect(session.snapshot?.states.count == 4)
        await settle(session)
        #expect(session.phase == .burning("Salon : 1 lampe en flammes, 3 lampes en blanc chaud"))
        #expect(hue.light("demo-lampadaire")?.activeEffect == .fire)
        #expect(hue.light("demo-lampadaire")?.brightness == 30)
        #expect(hue.light("demo-bureau")?.isOn == true)
        #expect(hue.light("demo-table")?.mirek == FireplaceRules.warmMirek)
        #expect(hue.light("demo-buffet")?.brightness == 30)

        await session.end(.restore)
        #expect(looks(hue) == before)
        #expect(session.phase == .idle)
        #expect(session.snapshot == nil)
    }

    @Test func chargerPlugIsNeverTouched() async {
        let (session, hue) = makeSession(room: "demo-bureau-piece")
        let plug = Look(hue.light("demo-prise-chargeur"))
        await session.begin()
        #expect(session.plan?.lightIds == ["demo-lampe-bureau"])
        await settle(session)
        #expect(hue.light("demo-lampe-bureau")?.isOn == true)
        #expect(Look(hue.light("demo-prise-chargeur")) == plug)
        await session.end(.restore)
        #expect(Look(hue.light("demo-prise-chargeur")) == plug)
        #expect(hue.light("demo-lampe-bureau")?.isOn == false)
    }

    @Test func releaseStopsTheFlamesWithoutRelightingTheRoom() async {
        let (session, hue) = makeSession()
        await session.begin()
        await settle(session)
        try? await hue.allOff()
        await session.end(.release)
        #expect(hue.light("demo-lampadaire")?.activeEffect == nil)
        #expect(hue.lights(in: "demo-salon").allSatisfy { !$0.isOn })
    }

    @Test func secondBeginKeepsTheOriginalSnapshot() async {
        let (session, hue) = makeSession()
        let before = looks(hue)
        await session.begin()
        await settle(session)
        await session.begin()
        await session.end(.restore)
        #expect(looks(hue) == before)
    }

    @Test func endingWhileStartingStillRestores() async {
        let (session, hue) = makeSession()
        let before = looks(hue)
        await session.begin()
        await session.end(.restore)
        #expect(looks(hue) == before)
        #expect(!session.isActive)
    }

    @Test func snapshotOnDiskIsRestoredAfterTheAppWasKilled() async {
        let (session, hue) = makeSession()
        let before = looks(hue)
        await session.begin()
        await settle(session)
        #expect(store.load(FireplaceMemory.self, key: FireplaceSession.memoryKey) != nil)
        #expect(hue.light("demo-lampadaire")?.activeEffect == .fire)

        // App tuée pendant le feu : le pont garde les flammes, une nouvelle session repart du disque.
        let relaunched = FireplaceSession(hue: { hue }, settings: SettingsStore(store: store), store: store, clock: clock)
        await relaunched.restoreAfterRelaunch()
        #expect(looks(hue) == before)
        #expect(store.load(FireplaceMemory.self, key: FireplaceSession.memoryKey) == nil)
    }

    @Test func closingNormallyForgetsTheSnapshotOnDisk() async {
        let (session, _) = makeSession()
        await session.begin()
        await settle(session)
        await session.end(.restore)
        #expect(store.load(FireplaceMemory.self, key: FireplaceSession.memoryKey) == nil)
    }

    @Test func staleSnapshotIsForgottenWithoutTouchingTheLamps() async throws {
        let (session, hue) = makeSession()
        let snapshot = LightSnapshot(takenAt: clock.now, states: [LightState(lightId: "demo-lampadaire", isOn: false, brightness: 10)])
        let step = FireplaceStep(lightId: "demo-lampadaire", action: .effect(.fire, LightPatch(on: true)))
        try store.save(FireplaceMemory(snapshot: snapshot, effectLightIds: [], steps: [step],
                                       savedAt: clock.now.addingTimeInterval(-4 * 3600)),
                       key: FireplaceSession.memoryKey)
        await session.restoreAfterRelaunch()
        #expect(hue.light("demo-lampadaire")?.isOn == true)
        #expect(store.load(FireplaceMemory.self, key: FireplaceSession.memoryKey) == nil)
    }

    @Test func lampsChangedSinceTheCrashKeepTheirNewState() async throws {
        let (session, hue) = makeSession()
        let before = looks(hue)
        await session.begin()
        await settle(session)
        // Pendant que l'app était arrêtée : lampadaire repris à la main, table passée en blanc froid.
        try await hue.stopEffect(on: "demo-lampadaire")
        try await hue.setLight("demo-lampadaire", LightPatch(brightness: 80))
        try await hue.setLight("demo-table", LightPatch(mirek: 250))
        let lampadaire = Look(hue.light("demo-lampadaire"))
        let table = Look(hue.light("demo-table"))

        let relaunched = FireplaceSession(hue: { hue }, settings: SettingsStore(store: store), store: store, clock: clock)
        await relaunched.restoreAfterRelaunch()
        #expect(Look(hue.light("demo-lampadaire")) == lampadaire)
        #expect(Look(hue.light("demo-table")) == table)
        #expect(Look(hue.light("demo-buffet")) == before["demo-buffet"])
        #expect(Look(hue.light("demo-bureau")) == before["demo-bureau"])
        #expect(store.load(FireplaceMemory.self, key: FireplaceSession.memoryKey) == nil)
    }

    @Test func recoveryWaitsForTheBridgeAndResumesWhenItIsBack() async {
        let demo = DemoHueService()
        let gated = GatedHue(demo)
        let settings = SettingsStore(store: InMemoryLocalStore())
        let session = FireplaceSession(hue: { gated }, settings: settings, store: store, clock: clock)
        let before = looks(demo)
        await session.begin()
        await settle(session)

        gated.connectionOverride = .unreachable("hors ligne")
        let relaunched = FireplaceSession(hue: { gated }, settings: settings, store: store, clock: clock)
        let recovery = Task { await relaunched.restoreAfterRelaunch() }
        for _ in 0..<40 {
            clock.advance(by: 2)
            await Task.yield()
        }
        await recovery.value
        #expect(demo.light("demo-lampadaire")?.activeEffect == .fire)
        #expect(store.load(FireplaceMemory.self, key: FireplaceSession.memoryKey) != nil)

        gated.connectionOverride = nil
        for _ in 0..<500 where store.load(FireplaceMemory.self, key: FireplaceSession.memoryKey) != nil {
            await Task.yield()
        }
        #expect(looks(demo) == before)
        #expect(store.load(FireplaceMemory.self, key: FireplaceSession.memoryKey) == nil)
    }

    @Test func closingWhileWaitingForAPreviousRestoreLightsNothing() async {
        let demo = DemoHueService()
        let gated = GatedHue(demo)
        let session = FireplaceSession(hue: { gated }, settings: SettingsStore(store: InMemoryLocalStore()), store: store,
                                       clock: clock)
        let before = looks(demo)
        await session.begin()
        await settle(session)

        gated.holdsRestore = true
        let closing = Task { await session.end(.restore) }
        while !gated.restoreStarted { await Task.yield() }
        let opening = Task { await session.begin() }
        for _ in 0..<20 { await Task.yield() }
        let closingAgain = Task { await session.end(.restore) }
        for _ in 0..<20 { await Task.yield() }
        gated.releaseRestore()
        await closing.value
        await opening.value
        await closingAgain.value
        #expect(!session.isActive)
        #expect(session.phase == .idle)
        #expect(looks(demo) == before)
        #expect(demo.light("demo-lampadaire")?.activeEffect == nil)
    }

    @Test func aModeTakingTheLampsPutsTheFireOutFirst() async throws {
        let services = AppServices(environment: .preview())
        let before = services.hue.lights(in: "demo-salon").map { Look($0) }
        services.router.present(.fireplace)
        await services.fireplace.begin()
        await settle(services.fireplace)
        #expect(services.hue.light("demo-lampadaire")?.activeEffect == .fire)

        try await services.house.activateMode(.cinema)
        #expect(!services.fireplace.isActive)
        #expect(services.router.screen != .fireplace)
        try await services.house.deactivateMode(.cinema)
        // Le cinéma rend l'état d'après la cheminée, sans flammes.
        #expect(services.hue.light("demo-lampadaire")?.activeEffect == nil)
        #expect(services.hue.lights(in: "demo-salon").map { Look($0) } != before)
    }

    @Test func hueNotLinkedLeavesOnlyTheScreenFire() async {
        let settings = SettingsStore(store: InMemoryLocalStore())
        let session = FireplaceSession(hue: { UnlinkedHue() }, settings: settings, store: store, clock: clock)
        await session.begin()
        #expect(session.phase == .unavailable("Hue n'est pas relié : le feu brûle seulement à l'écran."))
        #expect(!session.isActive)
        await session.end(.restore)
        #expect(session.phase == .idle)
    }
}

/// Hue jamais appairé : aucune commande ne doit partir.
@MainActor
@Observable
private final class UnlinkedHue: HueService {
    let mode = ServiceMode.live
    let health = ServiceHealth.ok
    let connection = HueConnection.notConfigured
    let lights: [Light] = []
    let rooms: [Room] = [Room(id: "salon", name: "Salon")]
    let zones: [Zone] = []
    let scenes: [HueScene] = []
    let lastError: String? = nil
    let chargerPlugId: Light.ID? = nil

    func start() async {}
    func stop() {}
    func setLight(_ id: Light.ID, _ patch: LightPatch) async throws { Issue.record("commande inattendue") }
    func setRoom(_ id: Room.ID, _ patch: LightPatch) async throws { Issue.record("commande inattendue") }
    func allOff() async throws {}
    func activateScene(_ id: HueScene.ID) async throws -> Bool { true }
    func playEffect(_ effect: LightEffect, on lightId: Light.ID) async throws { Issue.record("commande inattendue") }
    func stopEffect(on lightId: Light.ID) async throws {}
    func blink(_ lightId: Light.ID) async throws {}
    func snapshot(_ lightIds: [Light.ID]) -> LightSnapshot { LightSnapshot(takenAt: .now, states: []) }
    func restore(_ snapshot: LightSnapshot) async throws { Issue.record("restauration inattendue") }
    func discoverBridges() async -> [BridgeCandidate] { [] }
    func pair(host: String) async throws {}
    func unpair() {}
}

/// Hue de démo dont on peut couper la connexion et retenir la restauration.
@MainActor
@Observable
private final class GatedHue: HueService {
    let base: DemoHueService
    var connectionOverride: HueConnection?
    @ObservationIgnored var holdsRestore = false
    @ObservationIgnored private(set) var restoreStarted = false
    @ObservationIgnored private var waiters: [CheckedContinuation<Void, Never>] = []

    init(_ base: DemoHueService) {
        self.base = base
    }

    func releaseRestore() {
        holdsRestore = false
        waiters.forEach { $0.resume() }
        waiters = []
    }

    var mode: ServiceMode { base.mode }
    var health: ServiceHealth { base.health }
    var connection: HueConnection { connectionOverride ?? base.connection }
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
    func activateScene(_ id: HueScene.ID) async throws -> Bool { try await base.activateScene(id) }
    func playEffect(_ effect: LightEffect, on lightId: Light.ID) async throws { try await base.playEffect(effect, on: lightId) }
    func stopEffect(on lightId: Light.ID) async throws { try await base.stopEffect(on: lightId) }
    func blink(_ lightId: Light.ID) async throws {}
    func snapshot(_ lightIds: [Light.ID]) -> LightSnapshot { base.snapshot(lightIds) }

    func restore(_ snapshot: LightSnapshot) async throws {
        restoreStarted = true
        if holdsRestore {
            await withCheckedContinuation { waiters.append($0) }
        }
        try await base.restore(snapshot)
    }

    func discoverBridges() async -> [BridgeCandidate] { [] }
    func pair(host: String) async throws {}
    func unpair() {}
}
