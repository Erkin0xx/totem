import Foundation
import Testing
import UIKit
@testable import Totem

@MainActor
struct ScreenModesTests {
    let clock = TestClock(iso("2026-12-07T22:30:00+01:00"))
    let secrets = InMemorySecretStore()

    /// Un code de sortie est réglé par défaut : sans lui, le mode Invité refuse de s'ouvrir.
    func makeServices(exitCode: String = "1234", store: any LocalStore = InMemoryLocalStore()) -> AppServices {
        try? secrets.set(exitCode, for: .guestExitCode)
        let environment = ServiceEnvironment(clock: clock, time: .paris, secrets: secrets, store: store,
                                             http: NtfyRecordingTransport(), defaultMode: .demo)
        let services = AppServices(environment: environment)
        services.settings.value.hue.chargerPlugId = "demo-prise-chargeur"
        services.settings.value.screens.goodNightBedsideLightId = "demo-chevet"
        return services
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<2_000 where !condition() { await Task.yield() }
    }

    // MARK: Bonne nuit

    @Test func goodNightRunsItsStepsThenGoesDark() async throws {
        let services = makeServices()
        await services.music.play()
        try await services.house.activateMode(.goodNight)
        #expect(services.router.screen == .goodNight)
        let handler = try #require(GoodNightModeHandler.current(services))
        await waitUntil { handler.routine.phase == .summary }
        #expect(handler.routine.phase == .summary)

        let lit = services.hue.lights.filter(\.isOn).map(\.id).sorted()
        #expect(lit == ["demo-chevet", "demo-prise-chargeur"])
        #expect(services.hue.light("demo-chevet")?.brightness == 10)
        #expect(!services.music.isPlaying)
        #expect(handler.routine.state(of: .lights) == .done("3 lampes"))
        #expect(handler.routine.state(of: .bedside) == .done("Chevet"))
        #expect(handler.routine.state(of: .music) == .done("Lumière bleue"))
        #expect(handler.routine.summary?.day == iso("2026-12-08T00:00:00+01:00"))
        #expect(handler.routine.summary?.bins.map(\.label) == ["Bac vert"])

        clock.advance(by: 30)
        await waitUntil { handler.routine.phase == .dark }
        #expect(handler.routine.phase == .dark)
        #expect(services.device.brightness == 0)

        handler.wakeBriefly()
        #expect(handler.routine.phase == .awake)
        #expect(services.device.brightness == GoodNightModeHandler.awakeBrightness)
        clock.advance(by: 15)
        await waitUntil { handler.routine.phase == .dark }
        #expect(handler.routine.phase == .dark)

        try await services.house.deactivateMode(.goodNight)
        #expect(services.router.screen == nil)
        #expect(services.device.brightness == 1)
        #expect(!services.modes.isActive(.goodNight))
    }

    @Test func goodNightNamesTheStoppedTrack() {
        #expect(GoodNightRules.musicStepLabel(wasPlaying: true, title: " Lumière bleue ", stillPlaying: false) == "Lumière bleue")
        #expect(GoodNightRules.musicStepLabel(wasPlaying: true, title: nil, stillPlaying: false) == "Lecture arrêtée")
        #expect(GoodNightRules.musicStepLabel(wasPlaying: true, title: "  ", stillPlaying: false) == "Lecture arrêtée")
        #expect(GoodNightRules.musicStepLabel(wasPlaying: false, title: "Lumière bleue", stillPlaying: false) == "Rien en lecture")
        #expect(GoodNightRules.musicStepLabel(wasPlaying: true, title: "Lumière bleue", stillPlaying: true) == nil)
    }

    @Test func goodNightWithNothingPlaying() async throws {
        let services = makeServices()
        await services.music.pause()
        try await services.house.activateMode(.goodNight)
        let handler = try #require(GoodNightModeHandler.current(services))
        await waitUntil { handler.routine.phase == .summary }
        #expect(handler.routine.state(of: .music) == .done("Rien en lecture"))
    }

    @Test func goodNightEndsAtWakeTime() async throws {
        let services = makeServices()
        try await services.house.activateMode(.goodNight)
        let handler = try #require(GoodNightModeHandler.current(services))
        await waitUntil { handler.routine.phase == .summary }
        clock.advance(by: 30)
        await waitUntil { handler.routine.phase == .dark }
        clock.set(iso("2026-12-08T07:00:00+01:00"))
        await waitUntil { !services.modes.isActive(.goodNight) }
        #expect(!services.modes.isActive(.goodNight))
        #expect(services.router.screen == nil)
        #expect(services.device.brightness == 1)
    }

    @Test func goodNightToleratesAMissingBedside() async throws {
        let services = makeServices()
        services.settings.value.screens.goodNightBedsideLightId = "disparue"
        try await services.house.activateMode(.goodNight)
        let handler = try #require(GoodNightModeHandler.current(services))
        await waitUntil { handler.routine.phase == .summary }
        #expect(handler.routine.state(of: .bedside) == .failed("Lampe introuvable"))
        #expect(handler.routine.state(of: .music) == .done("Lumière bleue"))
        if case .done = handler.routine.state(of: .lights) {} else { Issue.record("le fondu doit continuer") }
    }

    @Test func darkNowSkipsTheSummary() async throws {
        let services = makeServices()
        try await services.house.activateMode(.goodNight)
        let handler = try #require(GoodNightModeHandler.current(services))
        await waitUntil { handler.routine.phase == .summary }
        handler.goDark()
        #expect(handler.routine.phase == .dark)
        clock.advance(by: 30)
        for _ in 0..<200 { await Task.yield() }
        #expect(handler.routine.phase == .dark)
    }

    @Test func cancellingGoodNightStopsTheRoutine() async throws {
        let services = makeServices()
        let litBefore = services.hue.lights.filter(\.isOn).map(\.id).sorted()
        try await services.house.activateMode(.goodNight)
        let handler = try #require(GoodNightModeHandler.current(services))
        // « Annuler » avant que la routine ait pu avancer : plus aucune lampe ni étape ne doit bouger.
        try await services.house.deactivateMode(.goodNight)
        for _ in 0..<200 { await Task.yield() }
        #expect(handler.routine.phase == .idle)
        #expect(handler.routine.steps.isEmpty)
        #expect(handler.routine.summary == nil)
        #expect(services.hue.lights.filter(\.isOn).map(\.id).sorted() == litBefore)
    }

    @Test func reactivatingGoodNightRunsASingleRoutine() async throws {
        let services = makeServices()
        try await services.house.activateMode(.goodNight)
        let handler = try #require(GoodNightModeHandler.current(services))
        try await services.house.deactivateMode(.goodNight)
        try await services.house.activateMode(.goodNight)
        await waitUntil { handler.routine.phase == .summary }
        #expect(handler.routine.phase == .summary)
        #expect(handler.routine.state(of: .lights) == .done("3 lampes"))
        clock.advance(by: 30)
        await waitUntil { handler.routine.phase == .dark }
        try await services.house.deactivateMode(.goodNight)
        clock.advance(by: 30)
        for _ in 0..<200 { await Task.yield() }
        #expect(handler.routine.phase == .idle)
        #expect(handler.routine.steps.isEmpty)
        #expect(services.device.brightness == 1)
    }

    @Test func guestScreenComesBackAfterGoodNight() async throws {
        let services = makeServices()
        try await services.house.activateMode(.guest)
        try await services.house.activateMode(.goodNight)
        #expect(services.router.screen == .goodNight)
        try await services.house.deactivateMode(.goodNight)
        #expect(services.router.screen == .guest)
    }

    // MARK: Invité

    @Test func guestModeRefusesToOpenWithoutAnExitCode() async throws {
        let services = makeServices(exitCode: "")
        await #expect(throws: GuestModeError.noExitCode) {
            try await services.house.activateMode(.guest)
        }
        #expect(!services.modes.isActive(.guest))
        #expect(services.router.screen == nil)
        #expect(GuestModeError.noExitCode.localizedDescription.contains("Réglages, Invités"))
    }

    @Test func claudeGuestCommandFailsWithoutAnExitCode() async {
        let services = makeServices(exitCode: "")
        let commands = DemoCommandsService()
        let runner = CommandRunner(commands: commands, house: services.house, clock: clock)
        let command = RemoteCommand(id: UUID(), action: "mode.activate", params: ["mode": .string("invite")],
                                    status: .pending, result: nil, source: "claude", createdAt: clock.now)
        commands.submit(command)
        await runner.handle(command)
        let stored = commands.recentCommands.first { $0.id == command.id }
        #expect(stored?.status == .failed)
        #expect(stored?.result == GuestModeError.noExitCode.localizedDescription)
    }

    @Test func guestExitNeedsTheCode() async throws {
        let services = makeServices()
        try await services.house.activateMode(.guest)
        let handler = try #require(GuestModeHandler.current(services))
        #expect(handler.requiresCode)
        #expect(await handler.attemptExit(code: "0000") == .rejected(remainingAttempts: 2))
        #expect(services.modes.isActive(.guest))
        #expect(services.router.screen == .guest)
        #expect(await handler.attemptExit(code: "1234") == .accepted)
        #expect(!services.modes.isActive(.guest))
        #expect(services.router.screen == nil)
    }

    @Test func guestExitIsLockedAfterThreeErrors() async throws {
        let services = makeServices()
        try await services.house.activateMode(.guest)
        let handler = try #require(GuestModeHandler.current(services))
        for _ in 0..<3 { _ = await handler.attemptExit(code: "9999") }
        #expect(await handler.attemptExit(code: "1234") == .locked(until: clock.now.addingTimeInterval(30)))
        #expect(services.modes.isActive(.guest))
        clock.advance(by: 30)
        #expect(await handler.attemptExit(code: "1234") == .accepted)
    }

    @Test func guestExitLockSurvivesARestart() async throws {
        let store = InMemoryLocalStore()
        let services = makeServices(store: store)
        try await services.house.activateMode(.guest)
        let handler = try #require(GuestModeHandler.current(services))
        for _ in 0..<3 { _ = await handler.attemptExit(code: "9999") }

        let restarted = makeServices(store: store)
        let restartedHandler = try #require(GuestModeHandler.current(restarted))
        #expect(restartedHandler.exitGuard == handler.exitGuard)
        #expect(await restartedHandler.attemptExit(code: "1234") == .locked(until: clock.now.addingTimeInterval(30)))
        clock.advance(by: 30)
        #expect(await restartedHandler.attemptExit(code: "1234") == .accepted)
        #expect(store.load(GuestExitGuard.self, key: GuestModeHandler.exitGuardKey) == GuestExitGuard())
    }

    @Test func guestModeIsRestoredAfterARestart() async throws {
        let store = InMemoryLocalStore()
        let services = makeServices(store: store)
        await GuestModeHandler.restoreIfNeeded(services)
        #expect(!services.modes.isActive(.guest))

        try await services.house.activateMode(.guest)
        #expect(GuestModeHandler.wasActive(in: store))
        let restarted = makeServices(store: store)
        await GuestModeHandler.restoreIfNeeded(restarted)
        #expect(restarted.modes.isActive(.guest))
        #expect(restarted.router.screen == .guest)

        try await restarted.house.deactivateMode(.guest)
        #expect(!GuestModeHandler.wasActive(in: store))
    }

    @Test func guestModeIsNotRestoredOnceTheCodeIsGone() async throws {
        let store = InMemoryLocalStore()
        let first = makeServices(store: store)
        try await first.house.activateMode(.guest)
        let restarted = makeServices(exitCode: "", store: store)
        await GuestModeHandler.restoreIfNeeded(restarted)
        #expect(!restarted.modes.isActive(.guest))
        #expect(!GuestModeHandler.wasActive(in: store))
        withExtendedLifetime(first) {}
    }

    @Test func guestScreenHidesEverythingButGoodNight() async throws {
        let services = makeServices()
        try await services.house.activateMode(.guest)
        for screen in [Screen.settings, .energy, .cooking(UUID())] {
            #expect(!services.router.present(screen))
        }
        #expect(services.router.screen == .guest)
    }

    // MARK: Retour à l'accueil

    @Test func returnsHomeAfterTheDelayAndClosesEverything() {
        let services = makeServices()
        let monitor = HomeReturnMonitor(services: services)
        services.settings.value.screens.homeReturnAfterMinutes = 5
        services.router.show(.weather)
        services.router.present(.energy)
        clock.advance(by: 4 * 60)
        #expect(!monitor.evaluate())
        clock.advance(by: 60)
        #expect(monitor.evaluate())
        #expect(services.router.screen == nil)
        #expect(services.router.page == .home)
        #expect(services.router.homeReturns == 1)
        // Une seule fois par période d'inactivité.
        clock.advance(by: 10 * 60)
        #expect(!monitor.evaluate())
        #expect(services.router.homeReturns == 1)
    }

    @Test func typingCountsAsAnInteraction() {
        let tracker = InteractionTracker()
        var interactions = 0
        tracker.onTouch = { interactions += 1 }
        tracker.installIfNeeded()
        tracker.installIfNeeded()
        NotificationCenter.default.post(name: UITextField.textDidChangeNotification, object: nil)
        NotificationCenter.default.post(name: UITextView.textDidChangeNotification, object: nil)
        #expect(interactions == 2)
    }

    @Test func interactionPostponesTheReturn() {
        let services = makeServices()
        let monitor = HomeReturnMonitor(services: services)
        services.router.present(.settings)
        clock.advance(by: 4 * 60)
        services.router.noteInteraction(at: clock.now)
        clock.advance(by: 4 * 60)
        #expect(!monitor.evaluate())
        #expect(services.router.screen == .settings)
        clock.advance(by: 60)
        #expect(monitor.evaluate())
        #expect(services.router.screen == nil)
    }

    @Test func cookingAndRecipesStay() {
        let services = makeServices()
        let monitor = HomeReturnMonitor(services: services)
        services.router.show(.recipes)
        clock.advance(by: 10 * 60)
        #expect(!monitor.evaluate())
        services.router.present(.cooking(UUID()))
        #expect(!monitor.evaluate())
        #expect(services.router.page == .recipes)
        // Réglages ouverts par-dessus les recettes : on ne lit plus la recette.
        services.router.dismiss()
        services.router.present(.settings)
        clock.advance(by: 5 * 60)
        #expect(monitor.evaluate())
        #expect(services.router.page == .home)
    }

    @Test func noReturnWhileATimerRingsOrInGuestMode() async throws {
        let services = makeServices()
        let monitor = HomeReturnMonitor(services: services)
        services.router.show(.music)
        services.kitchenTimers.alarm = SilentAlarm()
        services.kitchenTimers.start(name: "Riz", duration: 60)
        clock.advance(by: 10 * 60)
        services.kitchenTimers.tick()
        #expect(monitor.state.isTimerRinging)
        #expect(!monitor.evaluate())
        #expect(services.router.page == .music)

        let other = makeServices()
        let otherMonitor = HomeReturnMonitor(services: other)
        try await other.house.activateMode(.guest)
        clock.advance(by: 10 * 60)
        #expect(!otherMonitor.evaluate())
        #expect(other.router.screen == .guest)
    }

    @Test func codeNavigationAfterAReturnStartsANewPeriod() {
        let services = makeServices()
        let monitor = HomeReturnMonitor(services: services)
        services.router.show(.weather)
        clock.advance(by: 5 * 60)
        #expect(monitor.evaluate())
        // Une ambiance lancée à distance (`mode.activate`) met la page Musique, sans toucher.
        clock.advance(by: 60)
        services.router.show(.music)
        clock.advance(by: 4 * 60)
        #expect(!monitor.evaluate())
        clock.advance(by: 60)
        #expect(monitor.evaluate())
        #expect(services.router.page == .home)
    }

    @Test func clockGoingBackDoesNotBlockTheReturn() {
        let services = makeServices()
        let monitor = HomeReturnMonitor(services: services)
        services.router.show(.weather)
        clock.advance(by: 10 * 60)
        #expect(monitor.evaluate())
        clock.set(clock.now.addingTimeInterval(-3600))
        services.router.noteInteraction(at: clock.now)
        services.router.present(.settings)
        clock.advance(by: 5 * 60)
        #expect(monitor.evaluate())
        #expect(services.router.screen == nil)
    }

    @Test func goodNightStays() async throws {
        let services = makeServices()
        let monitor = HomeReturnMonitor(services: services)
        try await services.house.activateMode(.goodNight)
        #expect(services.router.screen == .goodNight)
        clock.advance(by: 60 * 60)
        #expect(monitor.state.isGoodNightMode)
        #expect(!monitor.evaluate())
        #expect(services.router.screen == .goodNight)
    }

    @Test func neverDisablesTheReturn() {
        let services = makeServices()
        services.settings.value.screens.homeReturnAfterMinutes = 0
        services.router.show(.weather)
        let monitor = HomeReturnMonitor(services: services)
        clock.advance(by: 86_400)
        #expect(!monitor.evaluate())
        #expect(services.router.page == .weather)
    }
}

@MainActor
private struct SilentAlarm: KitchenAlarm {
    func play() {}
}

struct ScreensSettingsDecodingTests {
    @Test func oldSettingsGetTheNewDefaults() throws {
        let json = Data(#"{"standbyAfterMinutes": 10, "guestWifiSSID": "Invites"}"#.utf8)
        let settings = try JSONCoding.decoder.decode(ScreensSettings.self, from: json)
        // Le délai de l'ancienne Veille devient celui du retour à l'accueil.
        #expect(settings.homeReturnAfterMinutes == 10)
        #expect(settings.guestWifiSSID == "Invites")
        #expect(settings.allOffShortcutName == "Totem Éteindre")
        #expect(settings.guestInfoText.isEmpty)
        #expect(settings.goodNightWakeTime == WallClock(hour: 7, minute: 0))
    }

    @Test func legacyDelaySurvivesASaveUnderTheNewKey() throws {
        let legacy = try JSONCoding.decoder.decode(ScreensSettings.self, from: Data(#"{"standbyAfterMinutes": 10}"#.utf8))
        let data = try JSONCoding.encoder.encode(legacy)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["standbyAfterMinutes"] == nil)
        #expect(object["homeReturnAfterMinutes"] as? Int == 10)
        #expect(try JSONCoding.decoder.decode(ScreensSettings.self, from: data).homeReturnAfterMinutes == 10)
    }

    @Test func homeReturnDelayDefaultsAndNewKeyWins() throws {
        let empty = try JSONCoding.decoder.decode(ScreensSettings.self, from: Data("{}".utf8))
        #expect(empty.homeReturnAfterMinutes == 5)
        let never = Data(#"{"standbyAfterMinutes": 0}"#.utf8)
        #expect(try JSONCoding.decoder.decode(ScreensSettings.self, from: never).homeReturnAfterMinutes == 0)
        let both = Data(#"{"standbyAfterMinutes": 10, "homeReturnAfterMinutes": 15}"#.utf8)
        #expect(try JSONCoding.decoder.decode(ScreensSettings.self, from: both).homeReturnAfterMinutes == 15)
        let unreadable = Data(#"{"homeReturnAfterMinutes": "beaucoup"}"#.utf8)
        #expect(try JSONCoding.decoder.decode(ScreensSettings.self, from: unreadable).homeReturnAfterMinutes == 5)
    }

    @Test func roundTrip() throws {
        var settings = ScreensSettings()
        settings.wazeDestinations = [WazeDestination(name: "Limoges", coordinates: Coordinates(latitude: 45.8336, longitude: 1.2611))]
        settings.goodNightWakeTime = WallClock(hour: 6, minute: 30)
        settings.homeReturnAfterMinutes = 15
        let data = try JSONCoding.encoder.encode(settings)
        #expect(try JSONCoding.decoder.decode(ScreensSettings.self, from: data) == settings)
    }
}
