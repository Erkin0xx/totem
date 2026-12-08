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

    @Test func fireplaceKeepsStandbyAway() {
        #expect(!StandbyRules.shouldEnter(now: iso("2026-12-08T21:00:00+01:00"), lastInteraction: iso("2026-12-08T20:00:00+01:00"),
                                          afterMinutes: 5, blockers: StandbyBlockers(isFireplace: true)))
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
        try store.save(FireplaceMemory(snapshot: snapshot, effectLightIds: [], savedAt: clock.now.addingTimeInterval(-13 * 3600)),
                       key: FireplaceSession.memoryKey)
        await session.restoreAfterRelaunch()
        #expect(hue.light("demo-lampadaire")?.isOn == true)
        #expect(store.load(FireplaceMemory.self, key: FireplaceSession.memoryKey) == nil)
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
    func activateScene(_ id: HueScene.ID) async throws {}
    func playEffect(_ effect: LightEffect, on lightId: Light.ID) async throws { Issue.record("commande inattendue") }
    func stopEffect(on lightId: Light.ID) async throws {}
    func blink(_ lightId: Light.ID) async throws {}
    func snapshot(_ lightIds: [Light.ID]) -> LightSnapshot { LightSnapshot(takenAt: .now, states: []) }
    func restore(_ snapshot: LightSnapshot) async throws { Issue.record("restauration inattendue") }
    func discoverBridges() async -> [BridgeCandidate] { [] }
    func pair(host: String) async throws {}
    func unpair() {}
}
