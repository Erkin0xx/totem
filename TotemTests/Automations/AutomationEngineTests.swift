import Foundation
import Testing
@testable import Totem

@MainActor
struct AutomationEngineTests {
    private func chambreIsOn(_ host: TestAutomationHost) -> Bool {
        host.hue.isRoomOn("demo-chambre")
    }

    private func journalTexts(_ engine: AutomationEngine) -> [String] {
        engine.journal.entries.map(\.text)
    }

    // MARK: Lumière du matin

    @Test func morningLightOnceThenOff() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T08:39:30+01:00")
        await engine.refreshOutlook()
        await engine.tick()
        #expect(!chambreIsOn(host))
        clock.set(iso("2026-12-07T08:40:00+01:00"))
        await engine.tick()
        #expect(chambreIsOn(host))
        await engine.tick()
        #expect(journalTexts(engine).filter { $0 == "Chambre : lumière allumée" }.count == 1)
        clock.set(iso("2026-12-07T09:10:00+01:00"))
        await engine.tick()
        #expect(!chambreIsOn(host))
        #expect(journalTexts(engine).first == "Chambre : lumière éteinte")
    }

    @Test func restartInTheWindowDoesNotReplay() async throws {
        let store = InMemoryLocalStore()
        let (first, host, clock) = makeEngine(at: "2026-12-07T08:41:00+01:00", store: store)
        await first.refreshOutlook()
        await first.tick()
        #expect(chambreIsOn(host))
        // Éteinte à la main, puis Totem redémarre.
        try await host.hue.setRoom("demo-chambre", LightPatch(on: false))
        let second = AutomationEngine(host: host, clock: clock, time: .paris, store: store)
        clock.set(iso("2026-12-07T08:45:00+01:00"))
        await second.refreshOutlook()
        await second.tick()
        #expect(!chambreIsOn(host))
        try await host.hue.setRoom("demo-chambre", LightPatch(on: true))
        clock.set(iso("2026-12-07T09:10:00+01:00"))
        await second.tick()
        #expect(!chambreIsOn(host))
        #expect(second.journal.entries.first?.text == "Chambre : lumière éteinte")
    }

    @Test func wakingUpAfterTheWindowDoesNotTurnOnTheRoom() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T08:30:00+01:00")
        await engine.refreshOutlook()
        await engine.tick()
        clock.set(iso("2026-12-07T09:30:00+01:00"))
        await engine.tick()
        #expect(!chambreIsOn(host))
        #expect(engine.journal.entries.isEmpty)
    }

    @Test func noCalendarAccessMeansNoMorningLight() async {
        let (engine, host, _) = makeEngine(at: "2026-12-07T08:40:00+01:00")
        host.stubCalendar.authorization = .denied
        await engine.refreshOutlook()
        await engine.tick()
        #expect(!chambreIsOn(host))
        #expect(journalTexts(engine) == ["Pas d'allumage aujourd'hui : Agenda non relié"])
    }

    @Test func holidayAndStatusSkipTheMorningLight() async {
        let (holiday, host, _) = makeEngine(at: "2026-12-25T08:40:00+01:00")
        await holiday.refreshOutlook()
        await holiday.tick()
        #expect(!chambreIsOn(host))
        #expect(journalTexts(holiday) == ["Pas d'allumage aujourd'hui : Jour férié"])

        let (rtt, rttHost, _) = makeEngine(at: "2026-12-08T08:40:00+01:00")
        rttHost.stubCalendar.statuses = [status(.rtt, from: "2026-12-08T00:00:00+01:00", through: "2026-12-08T00:00:00+01:00")]
        await rtt.refreshOutlook()
        await rtt.tick()
        #expect(!chambreIsOn(rttHost))
        #expect(journalTexts(rtt) == ["Pas d'allumage aujourd'hui : RTT"])
    }

    @Test func mondayAfterSpringForwardWithTheMinuteLoop() async {
        let (engine, host, clock) = makeEngine(at: "2026-03-29T00:00:00+01:00")
        var litAt: [Date] = []
        while clock.now < iso("2026-03-30T10:00:00+02:00") {
            if engine.outlook?.verdict(for: clock.now, time: .paris) == nil { await engine.refreshOutlook() }
            let wasOn = chambreIsOn(host)
            await engine.tick()
            if !wasOn, chambreIsOn(host) { litAt.append(clock.now) }
            clock.set(AutomationEngine.nextMinute(after: clock.now))
        }
        #expect(litAt == [iso("2026-03-30T08:40:00+02:00")])
        #expect(!chambreIsOn(host))
    }

    @Test func minuteAlignment() {
        #expect(AutomationEngine.nextMinute(after: iso("2026-12-07T08:39:59.500+01:00")) == iso("2026-12-07T08:40:00+01:00"))
        #expect(AutomationEngine.nextMinute(after: iso("2026-12-07T08:40:00+01:00")) == iso("2026-12-07T08:41:00+01:00"))
        // La nuit du passage à l'heure d'hiver, les minutes s'enchaînent en temps réel : 2:59 puis 2:00 de nouveau.
        #expect(AutomationEngine.nextMinute(after: iso("2026-10-25T02:59:00+02:00")) == iso("2026-10-25T02:00:00+01:00"))
    }

    // MARK: Écran

    @Test func brightnessFollowsTheSunWithoutFightingTheUser() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T12:00:00+01:00")
        await engine.tick()
        #expect(host.demoDevice.brightness == 1)
        #expect(engine.sun?.source == .computed)
        host.demoDevice.setBrightness(0.5)
        clock.set(iso("2026-12-07T12:05:00+01:00"))
        await engine.tick()
        #expect(host.demoDevice.brightness == 0.5)
        clock.set(iso("2026-12-07T22:00:00+01:00"))
        await engine.tick()
        #expect(host.demoDevice.brightness == 0.25)
    }

    @Test func brightnessIsLeftAloneByDefault() async {
        #expect(!AutomationSettings().screenBrightnessEnabled)
        let (engine, host, clock) = makeEngine(at: "2026-12-07T12:00:00+01:00") { $0.screenBrightnessEnabled = false }
        host.demoDevice.setBrightness(0.6)
        clock.set(iso("2026-12-07T22:00:00+01:00"))
        await engine.tick()
        #expect(host.demoDevice.brightness == 0.6)
        #expect(engine.brightnessTarget(at: clock.now) == nil)
    }

    @Test func turningTheCurveOffRestoresTheDayBrightnessOnce() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T22:00:00+01:00")
        await engine.tick()
        #expect(host.demoDevice.brightness == 0.25)
        host.settings.value.automations.screenBrightnessEnabled = false
        clock.set(iso("2026-12-07T22:01:00+01:00"))
        await engine.tick()
        #expect(host.demoDevice.brightness == 1)
        host.demoDevice.setBrightness(0.4)
        clock.set(iso("2026-12-07T22:02:00+01:00"))
        await engine.tick()
        #expect(host.demoDevice.brightness == 0.4)
    }

    @Test func curveTurnedOffDuringBlackoutComesBackAtDayBrightness() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T22:00:00+01:00")
        await engine.tick()
        host.router.isBlackout = true
        host.settings.value.automations.screenBrightnessEnabled = false
        clock.set(iso("2026-12-07T22:01:00+01:00"))
        await engine.tick()
        #expect(engine.state.brightnessBeforeBlackout == 1)
    }

    @Test func migrationThatTurnsTheCurveOffRestoresTheDayBrightness() async throws {
        let store = InMemoryLocalStore()
        var old = TotemSettings()
        old.version = 0
        old.automations.screenBrightnessEnabled = true
        old.automations.dayBrightness = 0.8
        try store.save(old, key: "settings")
        let settings = SettingsStore(store: store)
        #expect(settings.migrationTurnedOffBrightnessCurve)
        let clock = TestClock(iso("2026-12-07T22:00:00+01:00"))
        let host = TestAutomationHost(clock: clock, settings: settings)
        host.demoDevice.setBrightness(0.25)
        let engine = AutomationEngine(host: host, clock: clock, time: .paris, store: InMemoryLocalStore())
        await engine.tick()
        #expect(host.demoDevice.brightness == 0.8)
        #expect(!SettingsStore(store: store).migrationTurnedOffBrightnessCurve)
    }

    @Test func weatherSunTimesAreUsedOnceKnown() async {
        let (engine, host, _) = makeEngine(at: "2026-12-07T12:00:00+01:00")
        let demo = DemoWeatherService(clock: TestClock(iso("2026-12-07T12:00:00+01:00")), time: .paris)
        host.stubWeather.snapshot = demo.snapshot
        await engine.tick()
        #expect(engine.sun?.source == .weather)
        #expect(engine.sun?.sunrise == iso("2026-12-07T08:14:00+01:00"))
    }

    @Test(arguments: [HouseMode.goodNight, .guest])
    func dedicatedModesOwnTheScreen(mode: HouseMode) async throws {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T22:00:00+01:00")
        host.modes.register(InertModeHandler(mode))
        try await host.modes.activate(mode)
        host.demoDevice.setBrightness(0)
        await engine.tick()
        #expect(host.demoDevice.brightness == 0)
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        #expect(!host.router.isBlackout)
        await host.demoPresence.simulate(.arrive)
        await engine.handle(.make(.absent, .present, at: clock.now))
        #expect(host.demoDevice.brightness == 0)
        try await host.modes.deactivate(mode)
        await engine.tick()
        #expect(host.demoDevice.brightness == 0.25)
    }

    // MARK: Départ et arrivée

    @Test func departureTurnsEverythingOffButTheCharger() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T19:00:00+01:00")
        await engine.tick()
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        #expect(host.recordingHouse.calls == ["allOff", "music pause"])
        #expect(!host.hue.hasLightsToTurnOff)
        #expect(host.hue.light(DemoHueService.defaultChargerPlugId)?.isOn == true)
        #expect(host.router.isBlackout)
        #expect(host.demoDevice.brightness == 0)
        #expect(Set(engine.state.ambiance?.states.map(\.lightId) ?? []) == ["demo-lampadaire", "demo-buffet", "demo-table"])
        #expect(engine.state.forgottenCheckAt == iso("2026-12-07T19:02:00+01:00"))
        // Soirée : pas de pense-bête.
        #expect(host.sentTitles.isEmpty)
    }

    @Test func forgottenLightsAreReportedAfterTheDelay() async throws {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T19:00:00+01:00")
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        try await host.hue.setLight("demo-applique", LightPatch(on: true))
        clock.set(iso("2026-12-07T19:01:00+01:00"))
        await engine.tick()
        #expect(host.sentTitles.isEmpty)
        clock.set(iso("2026-12-07T19:02:00+01:00"))
        await engine.tick()
        #expect(host.sentTitles == ["Lampes oubliées"])
        let message = try #require(host.demoNotifier.recentMessages.first)
        #expect(message.body.contains("Applique"))
        #expect(message.actions.first?.url.absoluteString == "shortcuts://run-shortcut?name=Totem%20%C3%89teindre")
        clock.set(iso("2026-12-07T19:10:00+01:00"))
        await engine.tick()
        #expect(host.sentTitles == ["Lampes oubliées"])
    }

    @Test func nothingForgottenNoNotification() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T19:00:00+01:00")
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        clock.set(iso("2026-12-07T19:05:00+01:00"))
        await engine.tick()
        #expect(host.sentTitles.isEmpty)
    }

    @Test func morningDepartureSendsOneReminder() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T08:15:00+01:00")
        let demo = DemoWeatherService(clock: TestClock(clock.now), time: .paris)
        host.stubWeather.snapshot = demo.snapshot
        host.stubMessages.visibleMessages = [Message(id: UUID(), text: "Rendre le livre", author: nil, showFrom: nil,
                                                     expiresAt: nil, createdAt: clock.now)]
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        #expect(host.sentTitles == ["Pense-bête"])
        #expect(host.demoNotifier.recentMessages.first?.body.contains("Rendre le livre") == true)

        await host.demoPresence.simulate(.arrive)
        await engine.handle(.make(.absent, .present, at: clock.now))
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        #expect(host.sentTitles == ["Pense-bête"])
    }

    @Test func staleDepartureSendsNoReminder() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T09:30:00+01:00")
        host.stubMessages.visibleMessages = [Message(id: UUID(), text: "Rendre le livre", author: nil, showFrom: nil,
                                                     expiresAt: nil, createdAt: clock.now)]
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: iso("2026-12-07T08:00:00+01:00")))
        #expect(host.sentTitles.isEmpty)
        #expect(host.recordingHouse.calls.isEmpty)
    }

    @Test func lateDepartureOnlyUpdatesTheState() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T18:05:00+01:00")
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: iso("2026-12-07T08:00:00+01:00")))
        #expect(host.recordingHouse.calls.isEmpty)
        #expect(host.hue.hasLightsToTurnOff)
        #expect(!host.router.isBlackout)
        #expect(engine.state.ambiance == nil)
        #expect(engine.state.forgottenCheckAt == nil)
        #expect(engine.state.absentSince == iso("2026-12-07T08:00:00+01:00"))
        #expect(host.sentTitles.isEmpty)
        clock.set(iso("2026-12-07T18:06:00+01:00"))
        await engine.tick()
        #expect(!host.router.isBlackout)

        clock.set(iso("2026-12-07T18:07:00+01:00"))
        await host.demoPresence.simulate(.arrive)
        await engine.handle(.make(.absent, .present, at: clock.now))
        #expect(engine.state.absentSince == nil)
        #expect(!host.router.isBlackout)
        #expect(host.hue.isRoomOn("demo-entree"))
        #expect(host.hue.isRoomOn("demo-salon"))
    }

    @Test func guestsKeepTheHouseWhenErkiLeaves() async throws {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T08:15:00+01:00")
        host.modes.register(InertModeHandler(.guest))
        try await host.modes.activate(.guest)
        host.stubMessages.visibleMessages = [Message(id: UUID(), text: "Rendre le livre", author: nil, showFrom: nil,
                                                     expiresAt: nil, createdAt: clock.now)]
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        #expect(host.recordingHouse.calls.isEmpty)
        #expect(host.hue.hasLightsToTurnOff)
        #expect(!host.router.isBlackout)
        #expect(engine.state.forgottenCheckAt == nil)
        #expect(engine.state.absentSince == clock.now)
        #expect(host.sentTitles.isEmpty)
    }

    @Test func arrivalAfterDarkRestoresTheAmbiance() async throws {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T08:30:00+01:00")
        try await host.hue.activateScene("demo-detente")
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        let buffetBefore = engine.state.ambiance?.states.first { $0.lightId == "demo-buffet" }
        clock.set(iso("2026-12-07T18:30:00+01:00"))
        await host.demoPresence.simulate(.arrive)
        await engine.handle(.make(.absent, .present, at: clock.now))
        #expect(!host.router.isBlackout)
        #expect(host.demoDevice.brightness == 0.25)
        let buffet = host.hue.light("demo-buffet")
        #expect(buffet?.isOn == true)
        #expect(buffet?.colorHex == buffetBefore?.colorHex)
        #expect(host.hue.isRoomOn("demo-entree"))
        #expect(!host.hue.isRoomOn("demo-chambre"))
        #expect(engine.arrivalSummary?.lines == ["Rien de neuf depuis ton départ."])
    }

    @Test func arrivalSummaryStaysOutOfTheJournal() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T14:00:00+01:00")
        host.stubMessages.visibleMessages = [Message(id: UUID(), text: "Code de la porte 1234", author: nil, showFrom: nil,
                                                     expiresAt: nil, createdAt: clock.now)]
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: iso("2026-12-07T13:00:00+01:00")))
        await host.demoPresence.simulate(.arrive)
        await engine.handle(.make(.absent, .present, at: clock.now))
        #expect(engine.arrivalSummary?.lines.first?.contains("1234") == true)
        #expect(!engine.journal.entries.contains { $0.text.contains("1234") })
    }

    @Test func arrivalInDaylightLeavesTheLightsOff() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T08:30:00+01:00")
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        clock.set(iso("2026-12-07T14:00:00+01:00"))
        await host.demoPresence.simulate(.arrive)
        await engine.handle(.make(.absent, .present, at: clock.now))
        #expect(!host.hue.hasLightsToTurnOff)
        #expect(!host.router.isBlackout)
        #expect(host.demoDevice.brightness == 1)
    }

    @Test func lateArrivalEventOnlyWakesTheScreen() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T08:30:00+01:00")
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        clock.set(iso("2026-12-07T20:00:00+01:00"))
        await host.demoPresence.simulate(.arrive)
        await engine.handle(.make(.absent, .present, at: iso("2026-12-07T19:00:00+01:00")))
        #expect(!host.hue.hasLightsToTurnOff)
        #expect(!host.router.isBlackout)
    }

    @Test func blackoutClosesHandOpenedScreens() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T12:00:00+01:00")
        host.router.present(.energy)
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        #expect(host.router.isBlackout)
        #expect(host.router.screen == nil)

        let (other, otherHost, otherClock) = makeEngine(at: "2026-12-07T12:00:00+01:00")
        otherHost.router.present(.settings)
        await otherHost.demoPresence.simulate(.leave)
        await other.handle(.make(.present, .absent, at: otherClock.now))
        #expect(otherHost.router.screen == nil)

        let (guest, guestHost, guestClock) = makeEngine(at: "2026-12-07T12:00:00+01:00")
        guestHost.router.present(.guest)
        await guestHost.demoPresence.simulate(.leave)
        await guest.handle(.make(.present, .absent, at: guestClock.now))
        #expect(guestHost.router.screen == .guest)
    }

    @Test func touchLiftsTheBlackoutThenItComesBack() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T12:00:00+01:00")
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        #expect(host.router.isBlackout)
        clock.set(iso("2026-12-07T13:00:00+01:00"))
        host.router.isBlackout = false
        host.router.noteInteraction(at: clock.now)
        engine.blackoutChanged()
        #expect(host.demoDevice.brightness == 1)
        clock.set(iso("2026-12-07T13:04:00+01:00"))
        await engine.tick()
        #expect(!host.router.isBlackout)
        clock.set(iso("2026-12-07T13:05:00+01:00"))
        await engine.tick()
        #expect(host.router.isBlackout)
        #expect(host.demoDevice.brightness == 0)
    }

    @Test func startingWhileAwayDimsAfterTheRelockDelay() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T12:00:00+01:00")
        await host.demoPresence.simulate(.leave)
        clock.set(iso("2026-12-07T12:01:00+01:00"))
        // Totem redémarre : l'écran vient de s'afficher.
        host.router.noteInteraction(at: clock.now)
        let fresh = AutomationEngine(host: host, clock: clock, time: .paris, store: InMemoryLocalStore())
        _ = engine
        await fresh.tick()
        #expect(!host.router.isBlackout)
        clock.set(iso("2026-12-07T12:06:00+01:00"))
        await fresh.tick()
        #expect(host.router.isBlackout)
    }

    // MARK: Batterie

    @Test func chargerPlugFollowsTheBattery() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T12:00:00+01:00") { $0.batteryManagementEnabled = true }
        let plug = DemoHueService.defaultChargerPlugId
        host.demoDevice.setBatteryLevel(0.8)
        await engine.tick()
        #expect(host.hue.light(plug)?.isOn == false)
        #expect(!host.demoDevice.isCharging)
        #expect(engine.state.charge.pendingOn == false)
        clock.set(iso("2026-12-07T12:01:00+01:00"))
        await engine.tick()
        #expect(engine.state.charge.pendingOn == nil)
        host.demoDevice.setBatteryLevel(0.5)
        await engine.tick()
        #expect(host.hue.light(plug)?.isOn == false)
        host.demoDevice.setBatteryLevel(0.3)
        await engine.tick()
        #expect(host.hue.light(plug)?.isOn == true)
        #expect(host.demoDevice.isCharging)
        #expect(host.sentTitles.isEmpty)
        #expect(journalTexts(engine).first == "Prise du chargeur allumée à 30\u{00A0}%")
    }

    @Test func missingPlugAlertsOnce() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T12:00:00+01:00") { $0.batteryManagementEnabled = true }
        host.settings.value.hue.chargerPlugId = "prise-inconnue"
        host.demoDevice.setBatteryLevel(0.85)
        await engine.tick()
        #expect(host.sentTitles.isEmpty)
        clock.set(iso("2026-12-07T12:03:00+01:00"))
        await engine.tick()
        #expect(host.sentTitles == ["Charge de l'iPad"])
        clock.set(iso("2026-12-07T12:04:00+01:00"))
        await engine.tick()
        #expect(host.sentTitles == ["Charge de l'iPad"])
        #expect(engine.journal.entries.first?.isFailure == true)
    }

    /// Prise du chargeur placée dans la chambre (lumière du matin) ou dans l'entrée (arrivée) :
    /// hors règle de charge, elle ne doit jamais recevoir `on: true`.
    @Test(arguments: ["demo-chevet", "demo-applique"])
    func chargerPlugIsNeverTurnedOnThroughARoom(plugId: String) async throws {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T08:40:00+01:00")
        host.settings.value.hue.chargerPlugId = plugId
        try await host.hue.setLight(plugId, LightPatch(on: false))
        var plugStates: [Bool] = []
        func note() { plugStates.append(host.hue.light(plugId)?.isOn ?? true) }

        await engine.refreshOutlook()
        await engine.tick()
        #expect(host.hue.light("demo-plafonnier")?.isOn == true)
        note()
        clock.set(iso("2026-12-07T09:10:00+01:00"))
        await engine.tick()
        note()
        clock.set(iso("2026-12-07T09:15:00+01:00"))
        await host.demoPresence.simulate(.leave)
        await engine.handle(.make(.present, .absent, at: clock.now))
        note()
        clock.set(iso("2026-12-07T18:30:00+01:00"))
        await host.demoPresence.simulate(.arrive)
        await engine.handle(.make(.absent, .present, at: clock.now))
        #expect(host.hue.isRoomOn("demo-entree") || plugId == "demo-applique")
        note()

        #expect(!plugStates.contains(true))
    }

    @Test func batteryManagementOffNeverTouchesThePlug() async {
        let (engine, host, _) = makeEngine(at: "2026-12-07T12:00:00+01:00")
        host.demoDevice.setBatteryLevel(0.95)
        await engine.tick()
        #expect(host.hue.light(DemoHueService.defaultChargerPlugId)?.isOn == true)
    }

    // MARK: Cycle de vie

    @Test func startAndStopAreIdempotent() async {
        let (engine, _, _) = makeEngine(at: "2026-12-07T12:00:00+01:00")
        engine.start()
        engine.start()
        #expect(engine.isRunning)
        engine.stop()
        engine.stop()
        #expect(!engine.isRunning)
    }

    @Test func olderOutlookNeverReplacesANewerOne() async {
        let (engine, _, clock) = makeEngine(at: "2026-12-07T12:00:00+01:00")
        await engine.refreshOutlook()
        let newer = engine.outlook?.computedAt
        clock.set(iso("2026-12-07T11:00:00+01:00"))
        await engine.refreshOutlook()
        #expect(engine.outlook?.computedAt == newer)
    }

    @Test func restartingKeepsASingleBlackoutObservation() async {
        let (engine, host, clock) = makeEngine(at: "2026-12-07T12:00:00+01:00")
        engine.start()
        engine.stop()
        engine.start()
        host.router.isBlackout = true
        await Task.yield()
        host.router.isBlackout = false
        clock.set(iso("2026-12-07T12:00:30+01:00"))
        for _ in 0..<5 { await Task.yield() }
        engine.stop()
        #expect(!engine.isRunning)
    }

    @Test func journalIsPersistedAndBounded() async {
        let store = InMemoryLocalStore()
        let (engine, host, clock) = makeEngine(at: "2026-12-07T19:00:00+01:00", store: store)
        for minute in 0..<25 {
            clock.set(iso("2026-12-07T19:00:00+01:00").addingTimeInterval(Double(minute) * 120))
            await host.demoPresence.simulate(minute.isMultiple(of: 2) ? .leave : .arrive)
            await engine.handle(.make(minute.isMultiple(of: 2) ? .present : .absent,
                                      minute.isMultiple(of: 2) ? .absent : .present, at: clock.now))
        }
        #expect(engine.journal.entries.count == AutomationJournal.capacity)
        let reloaded = store.load(AutomationJournal.self, key: AutomationEngine.journalKey)
        #expect(reloaded?.entries.count == AutomationJournal.capacity)
    }
}

@MainActor
struct DemoDeviceServiceTests {
    @Test func batteryDrainsAndCharges() {
        let device = DemoDeviceService(clock: TestClock(iso("2026-12-07T12:00:00+01:00")))
        #expect(device.batteryLevel == 0.64)
        #expect(device.batteryState == .charging)
        device.step()
        #expect(device.batteryLevel == 0.65)
        device.simulateExternalPower(false)
        #expect(device.batteryState == .unplugged)
        device.step()
        device.step()
        #expect(device.batteryLevel == 0.63)
        device.setBatteryLevel(1)
        device.simulateExternalPower(true)
        #expect(device.batteryState == .full)
        device.step()
        #expect(device.batteryLevel == 1)
    }

    @Test func unreadableBattery() {
        let device = DemoDeviceService()
        device.setBatteryLevel(nil)
        #expect(device.batteryState == .unknown)
        #expect(AutomationStatusText.battery(level: nil, state: .unknown) == "Batterie illisible")
        #expect(AutomationStatusText.battery(level: 0.8, state: .charging) == "80\u{00A0}%, en charge")
    }
}
