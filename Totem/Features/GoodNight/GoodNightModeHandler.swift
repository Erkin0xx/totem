import Foundation

/// État de la routine Bonne nuit, lu par `GoodNightView`.
@MainActor
@Observable
final class GoodNightRoutine {
    enum Phase: Equatable {
        case idle
        /// Étapes en cours.
        case running
        /// Étapes finies, résumé du lendemain affiché avant l'écran sombre.
        case summary
        case dark
        /// Écran rallumé brièvement par un toucher.
        case awake
    }

    enum Step: CaseIterable, Identifiable {
        case lights, bedside, music, screen

        var id: Self { self }

        var label: String {
            switch self {
            case .lights: "Lumières en fondu"
            case .bedside: "Chevet tamisé"
            case .music: "Musique en pause"
            case .screen: "Écran sombre"
            }
        }
    }

    enum StepState: Equatable {
        case pending
        case done(String)
        case skipped(String)
        case failed(String)
    }

    fileprivate(set) var phase = Phase.idle
    fileprivate(set) var steps: [Step: StepState] = [:]
    fileprivate(set) var summary: NightSummary?

    func state(of step: Step) -> StepState {
        steps[step] ?? .pending
    }

    fileprivate func reset() {
        phase = .idle
        steps = [:]
        summary = nil
    }
}

/// Mode Bonne nuit : résumé du lendemain, fondu des lumières (sauf chevet et prise du chargeur),
/// chevet tamisé, musique en pause, puis écran sombre. Chaque étape tolère l'échec des autres.
///
/// Un toucher sur l'écran sombre le rallume brièvement (heure, résumé, bouton « Terminer la nuit »)
/// au lieu de sortir du mode : la nuit, un toucher sert surtout à lire l'heure, et sortir du mode
/// rallumerait l'accueil en pleine luminosité. Le mode se termine seul à l'heure du réveil.
@MainActor
final class GoodNightModeHandler: HouseModeHandler {
    /// Résumé affiché avant l'écran sombre.
    static let summaryDuration: Duration = .seconds(30)
    /// Durée d'un réveil bref de l'écran sombre.
    static let awakeDuration: Duration = .seconds(15)
    static let awakeBrightness = 0.3

    let mode = HouseMode.goodNight
    let routine = GoodNightRoutine()
    private unowned let services: AppServices
    private var task: Task<Void, Never>?
    private var awakeTask: Task<Void, Never>?
    private var brightnessBefore: Double?

    init(services: AppServices) {
        self.services = services
        ModeHandlerRegistry.register(self, services: services)
    }

    static func current(_ services: AppServices) -> GoodNightModeHandler? {
        ModeHandlerRegistry.handler(GoodNightModeHandler.self, mode: .goodNight, services: services)
    }

    private var clock: any AppClock { services.environment.clock }

    func activate() async throws {
        services.router.present(.goodNight)
        // Relancé alors qu'il tourne (bouton et commande de Claude) : la routine en cours continue.
        guard task == nil else { return }
        routine.reset()
        routine.phase = .running
        Log.app.info("Bonne nuit : début de la routine")
        task = Task { [weak self] in await self?.run() }
    }

    func deactivate() async throws {
        task?.cancel()
        task = nil
        awakeTask?.cancel()
        awakeTask = nil
        if let brightnessBefore {
            services.device.setBrightness(brightnessBefore)
            self.brightnessBefore = nil
        }
        routine.reset()
        services.router.dismiss(.goodNight)
        // Bonne nuit passe devant l'écran Invité : on le remet si les invités sont encore là.
        if services.modes.isActive(.guest) {
            services.router.present(.guest)
        }
        Log.app.info("Bonne nuit : fin")
    }

    // MARK: Routine

    private func run() async {
        await buildSummary()
        await fadeLights()
        await dimBedside()
        await pauseMusic()
        // « Écran sombre maintenant » a pu être touché pendant les étapes : on ne revient pas au résumé.
        if routine.phase == .running { routine.phase = .summary }
        if routine.phase == .summary {
            do {
                try await clock.sleep(for: Self.summaryDuration)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            if routine.phase == .summary { goDark() }
        }
        await waitForMorning()
    }

    private func buildSummary() async {
        let now = clock.now
        let time = services.environment.time
        let day = GoodNightRules.summaryDay(now: now, time: time)
        let events = await services.calendar.events(in: DateInterval(start: day, end: time.startOfDay(day, offsetDays: 1)))
        routine.summary = GoodNightRules.summary(now: now, time: time, events: events,
                                                 daily: services.weather.snapshot?.daily ?? [],
                                                 bins: services.settings.value.bins)
    }

    private func fadeLights() async {
        let hue = services.hue
        let settings = services.settings.value
        let ids = GoodNightRules.lightsToFade(hue.lights, bedsideId: settings.screens.goodNightBedsideLightId,
                                              chargerId: settings.hue.chargerPlugId)
        guard !ids.isEmpty else {
            routine.steps[.lights] = .done(hue.connection == .connected ? "Déjà éteintes" : "Hue non relié")
            return
        }
        var failures = 0
        for id in ids {
            do {
                try await hue.setLight(id, LightPatch(on: false, transitionMs: GoodNightRules.fadeMilliseconds))
            } catch {
                failures += 1
                Log.hue.error("Bonne nuit : lampe \(id, privacy: .public) non éteinte, \(error.localizedDescription, privacy: .public)")
            }
        }
        routine.steps[.lights] = switch failures {
        case 0: .done(ids.count == 1 ? "1 lampe" : "\(ids.count) lampes")
        case ids.count: .failed("Les lampes n'ont pas répondu")
        default: .failed("\(failures) sur \(ids.count) n'ont pas répondu")
        }
    }

    private func dimBedside() async {
        guard let id = services.settings.value.screens.goodNightBedsideLightId else {
            routine.steps[.bedside] = .skipped("Aucun chevet choisi")
            return
        }
        guard let light = services.hue.light(id) else {
            routine.steps[.bedside] = .failed("Lampe introuvable")
            return
        }
        do {
            try await services.hue.setLight(id, GoodNightRules.bedsidePatch(for: light))
            routine.steps[.bedside] = .done(light.name)
        } catch {
            Log.hue.error("Bonne nuit : chevet non réglé, \(error.localizedDescription, privacy: .public)")
            routine.steps[.bedside] = .failed(error.localizedDescription)
        }
    }

    private func pauseMusic() async {
        let music = services.music
        guard music.isPlaying else {
            routine.steps[.music] = .done("Rien en lecture")
            return
        }
        await music.pause()
        routine.steps[.music] = music.isPlaying ? .failed("La lecture continue") : .done("En pause")
    }

    private func waitForMorning() async {
        let wake = GoodNightRules.nextWake(after: clock.now, at: services.settings.value.screens.goodNightWakeTime,
                                           time: services.environment.time)
        do {
            try await clock.sleep(until: wake)
        } catch {
            return
        }
        guard !Task.isCancelled else { return }
        Log.app.info("Bonne nuit : heure du réveil")
        task = nil
        try? await services.modes.deactivate(.goodNight)
    }

    // MARK: Écran

    /// Écran sombre tout de suite (bouton du résumé), ou à la fin du résumé.
    func goDark() {
        guard routine.phase == .summary || routine.phase == .awake || routine.phase == .running else { return }
        awakeTask?.cancel()
        awakeTask = nil
        let device = services.device
        if brightnessBefore == nil { brightnessBefore = device.brightness }
        device.setBrightness(0)
        routine.phase = .dark
        routine.steps[.screen] = .done("Toucher pour rallumer")
    }

    /// Toucher sur l'écran sombre, ou nouveau toucher pendant le réveil : rallume pour un moment.
    func wakeBriefly() {
        guard routine.phase == .dark || routine.phase == .awake else { return }
        routine.phase = .awake
        services.device.setBrightness(Self.awakeBrightness)
        awakeTask?.cancel()
        let clock = clock
        let deadline = clock.now.addingTimeInterval(TimeInterval(Self.awakeDuration.components.seconds))
        awakeTask = Task { [weak self] in
            do {
                try await clock.sleep(until: deadline)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.goDark()
        }
    }
}
