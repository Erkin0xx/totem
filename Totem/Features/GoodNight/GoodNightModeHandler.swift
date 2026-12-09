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
    /// Routine annulée qui n'a pas encore rendu la main (une requête Hue en vol, par exemple).
    private var stoppingTask: Task<Void, Never>?
    /// Change à chaque activation et désactivation : une routine d'une génération périmée n'écrit plus rien.
    private var generation = 0
    private var awakeTask: Task<Void, Never>?
    private var brightnessBefore: Double?

    init(services: AppServices) {
        self.services = services
    }

    static func current(_ services: AppServices) -> GoodNightModeHandler? {
        services.modes.handler(for: .goodNight) as? GoodNightModeHandler
    }

    private var clock: any AppClock { services.environment.clock }

    func activate() async throws {
        services.router.present(.goodNight)
        // Réactivé juste après « Annuler » : on laisse l'ancienne routine finir de s'arrêter,
        // pour n'avoir jamais deux routines qui pilotent les lampes en même temps.
        if let stoppingTask {
            self.stoppingTask = nil
            await stoppingTask.value
        }
        // Relancé alors qu'il tourne (bouton et commande de Claude) : la routine en cours continue.
        guard task == nil else { return }
        generation += 1
        let generation = generation
        routine.reset()
        routine.phase = .running
        Log.app.info("Bonne nuit : début de la routine")
        task = Task { [weak self] in await self?.run(generation) }
    }

    func deactivate() async throws {
        generation += 1
        if let task {
            task.cancel()
            stoppingTask = task
        }
        task = nil
        awakeTask?.cancel()
        awakeTask = nil
        if let brightnessBefore {
            services.device.setBrightness(brightnessBefore)
            self.brightnessBefore = nil
        }
        routine.reset()
        // Bonne nuit passe devant l'écran Invité : on le remet si les invités sont encore là, sans animation
        // ni image intermédiaire où l'accueil d'Erki serait visible.
        if services.modes.isActive(.guest) {
            GuestModeHandler.presentWithoutAnimation(services) {
                services.router.dismiss(.goodNight)
                services.router.present(.guest)
            }
        } else {
            services.router.dismiss(.goodNight)
        }
        Log.app.info("Bonne nuit : fin")
    }

    // MARK: Routine

    private func isCurrent(_ generation: Int) -> Bool {
        generation == self.generation && !Task.isCancelled
    }

    private func record(_ state: GoodNightRoutine.StepState, for step: GoodNightRoutine.Step, _ generation: Int) {
        guard isCurrent(generation) else { return }
        routine.steps[step] = state
    }

    private func run(_ generation: Int) async {
        guard isCurrent(generation) else { return }
        await buildSummary(generation)
        guard isCurrent(generation) else { return }
        await fadeLights(generation)
        guard isCurrent(generation) else { return }
        await dimBedside(generation)
        guard isCurrent(generation) else { return }
        await pauseMusic(generation)
        guard isCurrent(generation) else { return }
        // « Écran sombre maintenant » a pu être touché pendant les étapes : on ne revient pas au résumé.
        if routine.phase == .running { routine.phase = .summary }
        if routine.phase == .summary {
            do {
                try await clock.sleep(for: Self.summaryDuration)
            } catch {
                return
            }
            guard isCurrent(generation) else { return }
            if routine.phase == .summary { goDark() }
        }
        await waitForMorning(generation)
    }

    private func buildSummary(_ generation: Int) async {
        let now = clock.now
        let time = services.environment.time
        let day = GoodNightRules.summaryDay(now: now, time: time)
        let events = await services.calendar.events(in: DateInterval(start: day, end: time.startOfDay(day, offsetDays: 1)))
        guard isCurrent(generation) else { return }
        routine.summary = GoodNightRules.summary(now: now, time: time, events: events,
                                                 daily: services.weather.snapshot?.daily ?? [],
                                                 bins: services.settings.value.bins)
    }

    private func fadeLights(_ generation: Int) async {
        let hue = services.hue
        let settings = services.settings.value
        let ids = GoodNightRules.lightsToFade(hue.lights, bedsideId: settings.screens.goodNightBedsideLightId,
                                              chargerId: settings.hue.chargerPlugId)
        guard !ids.isEmpty else {
            record(.done(hue.connection == .connected ? "Déjà éteintes" : "Hue non relié"), for: .lights, generation)
            return
        }
        var failures = 0
        for id in ids {
            guard isCurrent(generation) else { return }
            do {
                try await hue.setLight(id, LightPatch(on: false, transitionMs: GoodNightRules.fadeMilliseconds))
            } catch {
                failures += 1
                Log.hue.error("Bonne nuit : lampe \(id, privacy: .public) non éteinte, \(error.localizedDescription, privacy: .public)")
            }
        }
        let state: GoodNightRoutine.StepState = switch failures {
        case 0: .done(ids.count == 1 ? "1 lampe" : "\(ids.count) lampes")
        case ids.count: .failed("Les lampes n'ont pas répondu")
        default: .failed("\(failures) sur \(ids.count) n'ont pas répondu")
        }
        record(state, for: .lights, generation)
    }

    private func dimBedside(_ generation: Int) async {
        guard let id = services.settings.value.screens.goodNightBedsideLightId else {
            record(.skipped("Aucun chevet choisi"), for: .bedside, generation)
            return
        }
        guard let light = services.hue.light(id) else {
            record(.failed("Lampe introuvable"), for: .bedside, generation)
            return
        }
        do {
            try await services.hue.setLight(id, GoodNightRules.bedsidePatch(for: light))
            record(.done(light.name), for: .bedside, generation)
        } catch {
            Log.hue.error("Bonne nuit : chevet non réglé, \(error.localizedDescription, privacy: .public)")
            record(.failed(error.localizedDescription), for: .bedside, generation)
        }
    }

    private func pauseMusic(_ generation: Int) async {
        let music = services.music
        guard music.isPlaying else {
            record(.done("Rien en lecture"), for: .music, generation)
            return
        }
        // Le titre arrêté, comme le nom du chevet pour l'étape 2 : « En pause » répétait l'intitulé de l'étape.
        let title = music.nowPlaying?.title.nonEmptyTrimmed
        await music.pause()
        record(music.isPlaying ? .failed("La lecture continue") : .done(title ?? "Lecture arrêtée"), for: .music,
               generation)
    }

    private func waitForMorning(_ generation: Int) async {
        let wake = GoodNightRules.nextWake(after: clock.now, at: services.settings.value.screens.goodNightWakeTime,
                                           time: services.environment.time)
        do {
            try await clock.sleep(until: wake)
        } catch {
            return
        }
        guard isCurrent(generation) else { return }
        Log.app.info("Bonne nuit : heure du réveil")
        task = nil
        do {
            try await services.modes.deactivate(.goodNight)
        } catch {
            Log.app.error("Bonne nuit : fin au réveil impossible, \(error.localizedDescription, privacy: .public)")
        }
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
