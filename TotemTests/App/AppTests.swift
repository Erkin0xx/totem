import Foundation
import Testing
@testable import Totem

@MainActor
struct RouterTests {
    @Test func higherPriorityScreenWins() {
        let router = AppRouter()
        #expect(router.present(.energy))
        #expect(router.present(.guest))
        #expect(!router.present(.energy))
        #expect(router.screen == .guest)
        #expect(router.present(.goodNight))
        #expect(!router.present(.settings))
        #expect(router.screen == .goodNight)
    }

    @Test func dismissOnlyTargetsTheCurrentScreen() {
        let router = AppRouter()
        router.present(.settings)
        router.dismiss(.energy)
        #expect(router.screen == .settings)
        router.dismiss(.settings)
        #expect(router.screen == nil)
    }

    @Test func returnHomeClosesTheScreenAndShowsHome() {
        let router = AppRouter()
        router.show(.weather)
        router.present(.settings)
        #expect(router.returnHome())
        #expect(router.screen == nil)
        #expect(router.page == .home)
        #expect(router.homeReturns == 1)
        // Déjà sur l'accueil : rien ne bouge, mais les feuilles des pages sont prévenues.
        #expect(!router.returnHome())
        #expect(router.homeReturns == 2)
    }

    @Test func codeNavigationCountsAsActivityButNotTheAutomaticReturn() {
        let clock = TestClock(iso("2026-12-07T15:00:00+01:00"))
        let router = AppRouter(now: clock.now, clock: clock)
        router.show(.weather)
        #expect(router.activityCount == 1)
        router.returnHome()
        #expect(router.activityCount == 1)
        clock.advance(by: 600)
        router.show(.music)
        router.present(.settings)
        #expect(router.activityCount == 3)
        #expect(router.lastActivity == clock.now)
        // Même page : rien ne change.
        router.page = .music
        #expect(router.activityCount == 3)
        clock.advance(by: 60)
        router.noteInteraction(at: clock.now)
        #expect(router.activityCount == 4)
        #expect(router.lastActivity == clock.now)
    }
}

@MainActor
struct HouseControllerTests {
    func makeServices() -> AppServices {
        AppServices(environment: .preview())
    }

    @Test func setRoomByNameIgnoresAccents() async throws {
        let services = makeServices()
        try await services.house.setRoom(named: "entree", on: true, brightness: nil)
        #expect(services.hue.light("demo-applique")?.isOn == true)
        try await services.house.setRoom(named: "Entrée", on: false, brightness: nil)
        #expect(services.hue.light("demo-applique")?.isOn == false)
    }

    @Test func brightnessAloneTurnsTheRoomOn() async throws {
        let services = makeServices()
        try await services.house.setRoom(named: "Cuisine", on: nil, brightness: 30)
        #expect(services.hue.light("demo-suspension")?.isOn == true)
        #expect(services.hue.light("demo-suspension")?.brightness == 30)
    }

    @Test func unknownRoomAndSceneAreReported() async {
        let services = makeServices()
        await #expect(throws: HouseActionError.roomNotFound("Garage")) {
            try await services.house.setRoom(named: "Garage", on: true, brightness: nil)
        }
        await #expect(throws: HouseActionError.sceneNotFound("Disco")) {
            try await services.house.activateScene(named: "Disco", room: nil)
        }
        await #expect(throws: HouseActionError.nothingToChange) {
            try await services.house.setRoom(named: "Salon", on: nil, brightness: nil)
        }
    }

    @Test func sceneByNameAndRoom() async throws {
        let services = makeServices()
        try await services.house.activateScene(named: "cinema", room: "salon")
        #expect(services.hue.light("demo-buffet")?.colorHex == "#7A5CFF")
    }

    @Test func allOffKeepsTheChargerPlugInDemo() async throws {
        let services = makeServices()
        try await services.house.allOff()
        #expect(services.hue.lights.filter(\.isOn).map(\.id) == ["demo-prise-chargeur"])
    }

    @Test func cinemaModeRestoresTheLivingRoom() async throws {
        let services = makeServices()
        let before = services.hue.lights(in: "demo-salon")
        try await services.house.activateMode(.cinema)
        #expect(services.modes.isActive(.cinema))
        #expect(services.hue.light("demo-lampadaire")?.brightness == 15)
        try await services.house.deactivateMode(.cinema)
        #expect(!services.modes.isActive(.cinema))
        #expect(services.hue.lights(in: "demo-salon") == before)
    }

    @Test func goodNightEndsTheFilmWithoutReplayingIt() async throws {
        let services = makeServices()
        try await services.house.activateMode(.cinema)
        try await services.house.activateMode(.goodNight)
        #expect(!services.modes.isActive(.cinema))
        let cinema = services.modes.handler(for: .cinema) as? CinemaModeHandler
        #expect(cinema?.snapshot == nil)
        try await services.house.deactivateMode(.goodNight)
    }

    @Test func aFailedRestoreStillLetsTheFilmEnd() async throws {
        let modes = ModeController()
        let handler = FailingRestoreHandler()
        modes.register(handler)
        try await modes.activate(.cinema)
        await #expect(throws: HueError.lightsDidNotRespond) { try await modes.deactivate(.cinema) }
        #expect(modes.isActive(.cinema))
        try await modes.deactivate(.cinema)
        #expect(!modes.isActive(.cinema))
    }

    @Test func screenModesOpenTheirScreens() async throws {
        let services = makeServices()
        try services.environment.secrets.set("1234", for: .guestExitCode)
        try await services.house.activateMode(.guest)
        #expect(services.router.screen == .guest)
        try await services.house.activateMode(.goodNight)
        #expect(services.router.screen == .goodNight)
    }

    @Test func demoIsForcedWhileLiveIsNotDelivered() async {
        let services = makeServices()
        for domain in ServiceDomain.allCases where !AppServices.isLiveAvailable(domain) {
            await services.setMode(.live, for: domain)
            #expect(services.effectiveMode(for: domain) == .demo)
        }
    }
}

/// Sortie de mode qui échoue une fois, comme « Fin du film » avec une lampe débranchée.
@MainActor
private final class FailingRestoreHandler: HouseModeHandler {
    let mode = HouseMode.cinema
    private var pending = false

    func activate() async throws { pending = true }

    func deactivate() async throws {
        guard pending else { return }
        pending = false
        throw HueError.lightsDidNotRespond
    }
}

@MainActor
struct BroadcastTests {
    @Test func everySubscriberReceivesValues() async {
        let broadcast = Broadcast<Int>()
        let first = broadcast.stream()
        let second = broadcast.stream()
        broadcast.send(1)
        broadcast.send(2)
        broadcast.finish()
        var a: [Int] = []
        for await value in first { a.append(value) }
        var b: [Int] = []
        for await value in second { b.append(value) }
        #expect(a == [1, 2])
        #expect(b == [1, 2])
    }
}
