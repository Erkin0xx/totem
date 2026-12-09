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

    @Test func aCodeThatIsNotFourDigitsCountsAsMissing() async {
        #expect(GuestRules.activation(exitCode: "123") == .askForCode)
        #expect(GuestRules.activation(exitCode: "12a4") == .askForCode)
        #expect(GuestRules.validExitCode(" 1234 ") == "1234")
        let services = makeServices(exitCode: "12")
        await #expect(throws: GuestModeError.noExitCode) { try await services.house.activateMode(.guest) }
        await GuestModeHandler.activateOrAskForCode(services)
        #expect(services.router.screen == .settings)
        #expect(services.router.requestedSettingsRoute == SettingsRoute(.guests, target: .exitCode))
    }

    // MARK: Pages d'Erki cachées

    @Test func pagesAreHiddenWheneverTheGuestModeIsOnOrComingBack() {
        #expect(!GuestRules.hidesPages(screen: nil, isGuestActive: false, isRestoring: false))
        #expect(!GuestRules.hidesPages(screen: .settings, isGuestActive: false, isRestoring: false))
        #expect(GuestRules.hidesPages(screen: .guest, isGuestActive: false, isRestoring: false))
        #expect(GuestRules.hidesPages(screen: .goodNight, isGuestActive: true, isRestoring: false))
        #expect(GuestRules.hidesPages(screen: .settings, isGuestActive: true, isRestoring: false))
        #expect(GuestRules.hidesPages(screen: nil, isGuestActive: false, isRestoring: true))
    }

    @Test func pagesStayHiddenFromTheFirstFrameOfARestart() async throws {
        let store = InMemoryLocalStore()
        let first = makeServices(store: store)
        #expect(!first.router.isRestoringGuest)
        try await first.house.activateMode(.guest)
        let restarted = makeServices(store: store)
        #expect(restarted.router.isRestoringGuest)
        await GuestModeHandler.restoreIfNeeded(restarted)
        #expect(!restarted.router.isRestoringGuest)
        #expect(GuestRules.hidesPages(screen: restarted.router.screen, isGuestActive: restarted.modes.isActive(.guest),
                                      isRestoring: restarted.router.isRestoringGuest))
        withExtendedLifetime(first) {}
    }

    @Test func pagesComeBackWhenTheRestoreFails() async throws {
        let store = InMemoryLocalStore()
        let first = makeServices(store: store)
        try await first.house.activateMode(.guest)
        let restarted = makeServices(exitCode: "", store: store)
        #expect(restarted.router.isRestoringGuest)
        await GuestModeHandler.restoreIfNeeded(restarted)
        #expect(!restarted.router.isRestoringGuest)
        #expect(!GuestRules.hidesPages(screen: restarted.router.screen, isGuestActive: restarted.modes.isActive(.guest),
                                       isRestoring: restarted.router.isRestoringGuest))
        withExtendedLifetime(first) {}
    }

    @Test func goodNightHandsBackToTheGuestScreenWithoutShowingThePages() async throws {
        let services = makeServices()
        try await services.house.activateMode(.guest)
        try await services.house.activateMode(.goodNight)
        #expect(GuestRules.hidesPages(screen: services.router.screen, isGuestActive: services.modes.isActive(.guest),
                                      isRestoring: false))
        try await services.house.deactivateMode(.goodNight)
        #expect(services.router.screen == .guest)
    }

    @Test func goodNightHidesTomorrowsAgendaFromGuests() {
        let event = CalendarEvent(id: "e1", title: "Dentiste", start: clock.now, end: clock.now.addingTimeInterval(3600),
                                  isAllDay: false, location: nil, calendarId: "perso", calendarTitle: "Perso",
                                  colorHex: nil)
        #expect(GoodNightRules.visibleEvents([event], isGuest: false) == [event])
        #expect(GoodNightRules.visibleEvents([event], isGuest: true) == nil)
        #expect(GoodNightRules.visibleEvents([], isGuest: true) == nil)
    }

    // MARK: Activation depuis l'interface

    @Test func activatingWithoutACodeOpensTheGuestModeSettings() async {
        let services = makeServices(exitCode: "")
        await GuestModeHandler.activateOrAskForCode(services)
        #expect(!services.modes.isActive(.guest))
        #expect(services.router.screen == .settings)
        #expect(services.router.requestedSettingsRoute == SettingsRoute(.guests, target: .exitCode))
        #expect(services.router.takeRequestedSettingsRoute() == SettingsRoute(.guests, target: .exitCode))
        #expect(services.router.takeRequestedSettingsRoute() == nil)
    }

    @Test func activatingWithACodeShowsTheGuestScreen() async {
        let services = makeServices()
        await GuestModeHandler.activateOrAskForCode(services)
        #expect(services.modes.isActive(.guest))
        #expect(services.router.screen == .guest)
        #expect(services.router.requestedSettingsRoute == nil)
    }

    @Test func activatingFromTheSettingsReplacesThem() async {
        let services = makeServices()
        services.router.presentSettings(.guests)
        #expect(services.router.screen == .settings)
        await GuestModeHandler.activateOrAskForCode(services)
        #expect(services.router.screen == .guest)
    }

    @Test func settingsCannotOpenOverTheGuestScreen() async throws {
        let services = makeServices()
        try await services.house.activateMode(.guest)
        #expect(!services.router.presentSettings(.guests))
        #expect(services.router.requestedSettingsRoute == nil)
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
            == "Mode Invité impossible sans code de sortie : règle-le dans Réglages, Invités.")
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

    // MARK: Code de démo en Debug

    #if DEBUG
    @Test func debugGuestCodeOverridesTheKeychainWithoutWritingIt() throws {
        let base = InMemorySecretStore()
        try base.set("9876", for: .guestExitCode)
        try base.set("motdepasse", for: .guestWifiPassword)
        let overlay = DebugSecretOverlay(base: base, guestExitCode: "1234")
        #expect(overlay.string(for: .guestExitCode) == "1234")
        #expect(overlay.string(for: .guestWifiPassword) == "motdepasse")
        #expect(base.string(for: .guestExitCode) == "9876")
        try overlay.set("5555", for: .guestWifiPassword)
        #expect(base.string(for: .guestWifiPassword) == "5555")
    }

    @Test func debugGuestCodeIgnoresAnInvalidCode() {
        let base = InMemorySecretStore()
        for code in ["123", "12345", "12a4", ""] {
            #expect(DebugSecretOverlay(base: base, guestExitCode: code).overrides.isEmpty)
        }
        #expect(DebugSecretOverlay(base: base, guestExitCode: nil).overrides.isEmpty)
    }

    @Test func debugGuestCodeIsOnlyWrappedWhenPassed() throws {
        let defaults = try #require(UserDefaults(suiteName: "GuestModeTests.debug"))
        defaults.removePersistentDomain(forName: "GuestModeTests.debug")
        let base = InMemorySecretStore()
        #expect(DebugSecretOverlay.wrap(base, defaults: defaults) is InMemorySecretStore)
        defaults.set("4321", forKey: "TotemGuestCode")
        #expect(DebugSecretOverlay.wrap(base, defaults: defaults).string(for: .guestExitCode) == "4321")
        defaults.removePersistentDomain(forName: "GuestModeTests.debug")
    }
    #endif
}
