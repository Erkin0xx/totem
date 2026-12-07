import Foundation
import Testing
@testable import Totem

@MainActor
struct DemoMusicServiceTests {
    let clock = TestClock(iso("2026-12-07T20:00:00+01:00"))

    @Test func startsPlayingTheFirstTrackAtFortyTwoSeconds() {
        let music = DemoMusicService(clock: clock)
        #expect(music.isPlaying)
        #expect(music.nowPlaying?.title == "Lumière bleue")
        #expect(music.nowPlaying?.position == 42)
        #expect(music.nowPlaying?.duration == 245)
        #expect(music.nowPlaying?.colorHex == "#3B6FD9")
        #expect(music.volume == 0.42)
    }

    @Test func nextAndPreviousLoop() async {
        let music = DemoMusicService(clock: clock)
        await music.previous()
        #expect(music.nowPlaying?.title == "Les toits à cinq heures")
        await music.next()
        #expect(music.nowPlaying?.title == "Lumière bleue")
        await music.next()
        await music.next()
        #expect(music.nowPlaying?.title == "Les toits à cinq heures")
        await music.next()
        #expect(music.nowPlaying?.title == "Lumière bleue")
        #expect(music.nowPlaying?.position == 0)
    }

    @Test func positionFollowsTheClockAndChainsTracks() {
        let music = DemoMusicService(clock: clock)
        clock.advance(by: 10)
        #expect(music.nowPlaying?.position == 52)
        clock.advance(by: 245 - 52 + 3)
        #expect(music.nowPlaying?.title == "Sable et néons")
        #expect(music.nowPlaying?.position == 3)
    }

    @Test func trackChangeIsPublishedWhenTheTrackEnds() async {
        let music = DemoMusicService(clock: clock)
        await music.start()
        defer { music.stop() }
        await settle()
        #expect(music.trackIndex == 0)
        clock.advance(by: 245 - 42 + 1)
        for _ in 0..<1000 where music.trackIndex == 0 { await Task.yield() }
        #expect(music.trackIndex == 1)
        #expect(music.nowPlaying?.title == "Sable et néons")
    }

    @Test func pausedOrStoppedDemoDoesNotAdvance() async {
        let music = DemoMusicService(clock: clock)
        await music.start()
        await music.pause()
        clock.advance(by: 1000)
        await settle()
        #expect(music.trackIndex == 0)
        await music.play()
        music.stop()
        clock.advance(by: 1000)
        await settle()
        #expect(music.trackIndex == 0)
    }

    private func settle() async {
        for _ in 0..<50 { await Task.yield() }
    }

    @Test func pauseFreezesThePosition() async {
        let music = DemoMusicService(clock: clock)
        clock.advance(by: 8)
        await music.pause()
        #expect(!music.isPlaying)
        clock.advance(by: 600)
        #expect(music.nowPlaying?.position == 50)
        #expect(music.nowPlaying?.title == "Lumière bleue")
        await music.play()
        clock.advance(by: 5)
        #expect(music.nowPlaying?.position == 55)
    }

    @Test func playlistRestartsFromTheFirstTrack() async throws {
        let music = DemoMusicService(clock: clock)
        await music.next()
        await music.pause()
        try await music.playPlaylist("demo-jazz")
        #expect(music.isPlaying)
        #expect(music.nowPlaying?.title == "Lumière bleue")
        #expect(music.nowPlaying?.position == 0)
        await #expect(throws: MusicError.self) { try await music.playPlaylist("inconnue") }
    }

    @Test func simulatedVolumeIsClamped() {
        let music = DemoMusicService(clock: clock)
        music.setVolume(VolumeRules.stepped(music.volume, up: true))
        #expect(music.volume == 7.0 / 16)
        music.setVolume(2)
        #expect(music.volume == 1)
        #expect(!music.drivesSystemVolume)
    }
}

@MainActor
struct DemoAirPlayMonitorTests {
    @Test func receiverVisibilityFollowsTheSetName() {
        let monitor = DemoAirPlayMonitor()
        monitor.start(receiverName: "macbook d'erki")
        #expect(monitor.receiverVisible)
        monitor.start(receiverName: "Mac Studio")
        #expect(!monitor.receiverVisible)
        #expect(monitor.visibleReceivers == ["HomePod", "MacBook d'Erki", "Salon (Apple TV)"])
    }
}

@MainActor
struct CinemaModeTests {
    func makeServices() -> AppServices {
        AppServices(environment: .preview())
    }

    @Test func sceneChosenInSettingsWins() throws {
        let hue = DemoHueService()
        let scene = try CinemaRules.scene(in: hue.scenes, preferredId: "demo-detente")
        #expect(scene.id == "demo-detente")
    }

    @Test func fallsBackToASceneNamedCinema() throws {
        let hue = DemoHueService()
        #expect(try CinemaRules.scene(in: hue.scenes, preferredId: nil).id == "demo-cinema")
        #expect(try CinemaRules.scene(in: hue.scenes, preferredId: "supprimee").id == "demo-cinema")
    }

    @Test func noSceneIsAnError() {
        let scenes = DemoHueService().scenes.filter { $0.id != "demo-cinema" }
        #expect(throws: CinemaModeError.noScene) { try CinemaRules.scene(in: scenes, preferredId: nil) }
        #expect(throws: CinemaModeError.noScene) { try CinemaRules.scene(in: [], preferredId: "demo-detente") }
    }

    @Test func snapshotCoversTheSceneRoomOnly() {
        let hue = DemoHueService()
        let scene = hue.scenes.first { $0.id == "demo-cinema" }!
        #expect(Set(CinemaRules.lightIds(for: scene, lights: hue.lights)) == ["demo-lampadaire", "demo-buffet", "demo-table", "demo-bureau"])
        let roomless = HueScene(id: "z", name: "Cinéma", roomId: nil, roomName: nil)
        #expect(CinemaRules.lightIds(for: roomless, lights: hue.lights).count == hue.lights.count)
    }

    @Test func chosenSceneIsLaunchedAndLightsRestoredExactly() async throws {
        let services = makeServices()
        services.settings.value.music.cinemaSceneId = "demo-detente"
        let before = services.hue.lights
        try await services.house.activateMode(.cinema)
        #expect(services.modes.isActive(.cinema))
        #expect(services.hue.light("demo-lampadaire")?.brightness == 45)
        #expect(services.hue.light("demo-bureau")?.isOn == false)
        #expect(services.router.page == .music)
        try await services.house.deactivateMode(.cinema)
        #expect(!services.modes.isActive(.cinema))
        #expect(services.hue.lights == before)
    }

    @Test func simultaneousActivationsKeepTheFirstSnapshot() async throws {
        let services = makeServices()
        let before = services.hue.lights(in: "demo-salon")
        async let fromButton: Void = services.house.activateMode(.cinema)
        async let fromClaude: Void = services.house.activateMode(.cinema)
        _ = try await (fromButton, fromClaude)
        try await services.house.deactivateMode(.cinema)
        #expect(services.hue.lights(in: "demo-salon") == before)
    }

    @Test func activatingTwiceKeepsTheFirstSnapshot() async throws {
        let services = makeServices()
        let before = services.hue.lights(in: "demo-salon")
        try await services.house.activateMode(.cinema)
        try await services.house.activateMode(.cinema)
        try await services.house.deactivateMode(.cinema)
        #expect(services.hue.lights(in: "demo-salon") == before)
    }
}
