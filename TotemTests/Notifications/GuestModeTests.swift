import Foundation
import Testing
@testable import Totem

/// Profil Invité : activation depuis les Réglages ou le menu lune, renvoi vers la saisie du code, sortie par code.
@MainActor
struct GuestModeTests {
    let clock = TestClock(iso("2026-12-08T20:00:00+01:00"))
    let secrets = InMemorySecretStore()

    func makeServices(exitCode: String = "1234", store: any LocalStore = InMemoryLocalStore()) -> AppServices {
        try? secrets.set(exitCode, for: .guestExitCode)
        let environment = ServiceEnvironment(clock: clock, time: .paris, secrets: secrets, store: store,
                                             http: NtfyRecordingTransport(), defaultMode: .demo)
        return AppServices(environment: environment)
    }

    // MARK: Règle d'activation

    @Test func activationAsksForTheCodeWhenThereIsNone() {
        #expect(GuestRules.activation(exitCode: nil) == .askForCode)
        #expect(GuestRules.activation(exitCode: "") == .askForCode)
        #expect(GuestRules.activation(exitCode: "  \n") == .askForCode)
        #expect(GuestRules.activation(exitCode: "1234") == .activate)
    }

    // MARK: Activation depuis l'interface

    @Test func activatingWithoutACodeOpensTheGuestModeSettings() async {
        let services = makeServices(exitCode: "")
        await GuestModeHandler.activateOrAskForCode(services)
        #expect(!services.modes.isActive(.guest))
        #expect(services.router.screen == .settings)
        #expect(services.router.requestedSettingsSection == .guestMode)
        #expect(services.router.takeRequestedSettingsSection() == .guestMode)
        #expect(services.router.takeRequestedSettingsSection() == nil)
    }

    @Test func activatingWithACodeShowsTheGuestScreen() async {
        let services = makeServices()
        await GuestModeHandler.activateOrAskForCode(services)
        #expect(services.modes.isActive(.guest))
        #expect(services.router.screen == .guest)
        #expect(services.router.requestedSettingsSection == nil)
    }

    @Test func activatingFromTheSettingsReplacesThem() async {
        let services = makeServices()
        services.router.presentSettings(.guestMode)
        #expect(services.router.screen == .settings)
        await GuestModeHandler.activateOrAskForCode(services)
        #expect(services.router.screen == .guest)
    }

    @Test func settingsCannotOpenOverTheGuestScreen() async throws {
        let services = makeServices()
        try await services.house.activateMode(.guest)
        #expect(!services.router.presentSettings(.guestMode))
        #expect(services.router.requestedSettingsSection == nil)
        #expect(services.router.screen == .guest)
        for screen in [Screen.energy, .shopping, .fireplace, .cooking(UUID())] {
            #expect(!services.router.present(screen))
        }
        #expect(services.router.screen == .guest)
    }

    @Test func homeReturnAndBlackoutLeaveTheGuestScreen() async throws {
        let services = makeServices()
        try await services.house.activateMode(.guest)
        services.router.isBlackout = true
        #expect(services.router.screen == .guest)
        services.router.isBlackout = false
        let monitor = HomeReturnMonitor(services: services)
        services.settings.value.screens.homeReturnAfterMinutes = 1
        clock.advance(by: 10 * 60)
        #expect(!monitor.evaluate())
        #expect(services.router.screen == .guest)
    }

    @Test func claudeCommandStillActivatesTheGuestMode() async {
        let services = makeServices()
        let commands = DemoCommandsService()
        let runner = CommandRunner(commands: commands, house: services.house, clock: clock)
        let command = RemoteCommand(id: UUID(), action: "mode.activate", params: ["mode": .string("invite")],
                                    status: .pending, result: nil, source: "claude", createdAt: clock.now)
        commands.submit(command)
        await runner.handle(command)
        #expect(services.modes.isActive(.guest))
        #expect(services.router.screen == .guest)
    }

    @Test func noCodeErrorPointsToTheGuestModeSettings() {
        #expect(GuestModeError.noExitCode.localizedDescription
            == "Mode Invité impossible sans code de sortie : règle-le dans Réglages, Mode invité.")
    }

    // MARK: Redémarrage

    @Test func guestModeSurvivesARestartUntilTheCodeIsTyped() async throws {
        let store = InMemoryLocalStore()
        let first = makeServices(store: store)
        await GuestModeHandler.activateOrAskForCode(first)
        let restarted = makeServices(store: store)
        await GuestModeHandler.restoreIfNeeded(restarted)
        #expect(restarted.router.screen == .guest)
        let handler = try #require(GuestModeHandler.current(restarted))
        #expect(await handler.attemptExit(code: "1234") == .accepted)
        #expect(!GuestModeHandler.wasActive(in: store))
        withExtendedLifetime(first) {}
    }
}
