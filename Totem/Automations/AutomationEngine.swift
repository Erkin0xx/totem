import Foundation

/// Moteur des automatisations horaires, évalué à chaque minute au premier plan (CDC 5.5 et 5.6).
///
/// - Une seule file de travail : le tic de la minute, les arrivées et les départs passent l'un après
///   l'autre, sans s'entrelacer sur les `await`.
/// - Le tic est aligné sur la minute pleine et recalculé à chaque tour, donc sans dérive. Après une veille,
///   l'attente se termine aussitôt et le tic suivant juge sur l'heure réelle : les règles ont des fenêtres,
///   une action périmée n'est pas rejouée.
/// - Les verdicts des jours (fériés, statuts) sont calculés à part : l'API des jours fériés peut attendre
///   8 s hors ligne, le tic ne l'attend jamais.
/// - L'état persisté (`AutomationState`) rend chaque règle idempotente, même après un redémarrage.
@MainActor
@Observable
final class AutomationEngine {
    private(set) var state: AutomationState
    private(set) var journal: AutomationJournal
    private(set) var outlook: DayOutlook?
    private(set) var sun: SunTimes?
    private(set) var arrivalSummary: ArrivalDepartureRules.ArrivalSummary?
    private(set) var lastTick: Date?
    private(set) var isRunning = false


    static let stateKey = "automations-state"
    static let journalKey = "automations-journal"
    static let outlookMaxAge: TimeInterval = 5 * 60

    @ObservationIgnored let host: any AutomationHost
    @ObservationIgnored let clock: any AppClock
    @ObservationIgnored let time: TimeContext
    @ObservationIgnored private let store: any LocalStore

    @ObservationIgnored private var jobs: AsyncStream<Job>.Continuation?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var presenceTask: Task<Void, Never>?
    @ObservationIgnored private var presenceSource: ObjectIdentifier?
    @ObservationIgnored private var outlookTask: Task<Void, Never>?
    @ObservationIgnored private var outlookToken: UUID?
    @ObservationIgnored private var observationGeneration = 0
    @ObservationIgnored private var lastAppliedBrightness: Double?
    /// La courbe tenait la luminosité au dernier passage. À sa coupure (à la main ou par la migration de la
    /// décision 027), l'écran repasse une fois à la luminosité du jour : l'iPad mural ne se verrouille jamais et
    /// resterait sinon à la valeur de nuit.
    @ObservationIgnored private var curveHeldBrightness: Bool
    @ObservationIgnored private var blackoutLiftedAt = Date.distantPast
    @ObservationIgnored private var wasBlackout = false
    @ObservationIgnored private var savedState: AutomationState?
    @ObservationIgnored private var savedJournal: AutomationJournal?

    private enum Job: Sendable {
        case tick
        case presence(PresenceTransition)
    }

    convenience init(services: AppServices) {
        self.init(host: ServicesAutomationHost(services: services), clock: services.environment.clock,
                  time: services.environment.time, store: services.environment.store)
    }

    init(host: any AutomationHost, clock: any AppClock, time: TimeContext, store: any LocalStore) {
        self.host = host
        self.clock = clock
        self.time = time
        self.store = store
        let state = store.load(AutomationState.self, key: Self.stateKey) ?? AutomationState()
        let journal = store.load(AutomationJournal.self, key: Self.journalKey) ?? AutomationJournal()
        self.state = state
        self.journal = journal
        curveHeldBrightness = host.settings.migrationTurnedOffBrightnessCurve
            || host.settings.value.automations.screenBrightnessEnabled
        savedState = state
        savedJournal = journal
    }

    private var settings: AutomationSettings { host.settings.value.automations }

    // MARK: Cycle de vie

    func start() {
        guard !isRunning else { return }
        isRunning = true
        let (stream, continuation) = AsyncStream<Job>.makeStream(bufferingPolicy: .unbounded)
        jobs = continuation
        tasks.append(Task { [weak self] in
            for await job in stream {
                guard let self, !Task.isCancelled else { return }
                await self.process(job)
            }
        })
        let clock = self.clock
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                // Le moteur n'est pas retenu pendant l'attente : s'il disparaît avec le conteneur, la boucle s'arrête.
                guard let jobs = self?.jobs else { return }
                jobs.yield(.tick)
                // Marge de 50 ms : un réveil un poil en avance retomberait sur la minute qui s'achève.
                let wake = Self.nextMinute(after: clock.now).addingTimeInterval(0.05)
                do { try await clock.sleep(until: wake) } catch { return }
            }
        })
        subscribePresence()
        observationGeneration += 1
        observeBlackout(generation: observationGeneration)
        Log.automations.info("Moteur démarré")
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        tasks.forEach { $0.cancel() }
        tasks = []
        presenceTask?.cancel()
        presenceTask = nil
        presenceSource = nil
        outlookTask?.cancel()
        outlookTask = nil
        outlookToken = nil
        observationGeneration += 1
        jobs?.finish()
        jobs = nil
        Log.automations.info("Moteur arrêté")
    }

    /// Retour au premier plan : évaluation immédiate, sans attendre la minute suivante.
    func wake() {
        jobs?.yield(.tick)
    }

    static func nextMinute(after date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60 + 60)
    }

    private func process(_ job: Job) async {
        switch job {
        case .tick: await tick()
        case .presence(let transition): await handle(transition)
        }
    }

    private func subscribePresence() {
        let presence = host.presence
        let id = ObjectIdentifier(presence)
        guard id != presenceSource else { return }
        presenceTask?.cancel()
        presenceSource = id
        let stream = presence.transitions()
        presenceTask = Task { [weak self] in
            for await transition in stream {
                guard !Task.isCancelled else { return }
                self?.jobs?.yield(.presence(transition))
            }
        }
    }

    /// Un toucher lève l'écran noir (vue du socle) : la luminosité revient tout de suite, pas au tic suivant.
    /// Une seule observation vivante : celle de la génération en cours (un `stop()` puis `start()` change de génération).
    private func observeBlackout(generation: Int) {
        guard isRunning, generation == observationGeneration else { return }
        let router = host.router
        wasBlackout = router.isBlackout
        withObservationTracking {
            _ = router.isBlackout
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning, generation == self.observationGeneration else { return }
                self.blackoutChanged()
                self.observeBlackout(generation: generation)
            }
        }
    }

    func blackoutChanged() {
        let isBlackout = host.router.isBlackout
        defer { wasBlackout = isBlackout }
        guard wasBlackout, !isBlackout else { return }
        blackoutLiftedAt = clock.now
        restoreBrightness(now: clock.now)
        save()
    }

    // MARK: Tic

    func tick() async {
        let now = clock.now
        lastTick = now
        if isRunning { subscribePresence() }
        refreshOutlookIfNeeded(now: now)
        sun = SunTimes.resolve(for: now, forecast: host.weather.snapshot?.daily ?? [],
                               coordinates: host.settings.value.weather.coordinates, time: time)
        reconcilePresence(now: now)
        await runMorningLight(now: now)
        updateScreen(now: now)
        await runBattery(now: now)
        await runForgottenCheck(now: now)
        save()
    }

    /// Verdicts des jours à venir. Appelé hors du tic ; les tests l'attendent directement.
    func refreshOutlook() async {
        let now = clock.now
        let calendar = host.calendar
        let readable = calendar.authorization == .fullAccess
        let first = time.startOfDay(now)
        let interval = DateInterval(start: first, end: time.startOfDay(now, offsetDays: DayOutlook.horizonDays))
        let statuses = readable ? await calendar.dayStatuses(in: interval) : []
        guard !Task.isCancelled else { return }
        var verdicts: [Date: DayVerdict] = [:]
        for offset in 0..<DayOutlook.horizonDays {
            let day = time.startOfDay(now, offsetDays: offset)
            let holiday = await host.holidays.isHoliday(day)
            guard !Task.isCancelled else { return }
            verdicts[day] = WorkdayRule.verdict(for: day, isHoliday: holiday, statuses: statuses,
                                                calendarReadable: readable, time: time)
        }
        // Un calcul plus récent a pu finir pendant nos attentes : on ne l'écrase pas.
        guard !Task.isCancelled, (outlook?.computedAt ?? .distantPast) <= now else { return }
        outlook = DayOutlook(verdicts: verdicts, computedAt: now)
    }

    private func refreshOutlookIfNeeded(now: Date) {
        guard outlookTask == nil else { return }
        if let outlook, outlook.verdict(for: now, time: time) != nil,
           now.timeIntervalSince(outlook.computedAt) < Self.outlookMaxAge { return }
        let token = UUID()
        outlookToken = token
        outlookTask = Task { [weak self] in
            await self?.refreshOutlook()
            guard let self, self.outlookToken == token else { return }
            self.outlookTask = nil
            self.outlookToken = nil
        }
    }

    /// État de présence connu sans transition (démarrage pendant une absence, arrivée manquée app fermée).
    private func reconcilePresence(now: Date) {
        let presence = host.presence
        switch presence.state {
        case .absent where state.absentSince == nil:
            state.absentSince = presence.lastEvent?.createdAt ?? now
            // Absence apprise après coup : l'écran noir attend le délai sans toucher, comme après un toucher.
            blackoutLiftedAt = now
        case .present where state.absentSince != nil:
            state.absentSince = nil
            state.forgottenCheckAt = nil
            if host.router.isBlackout { setBlackout(false, now: now) }
        default:
            break
        }
    }

    // MARK: Lumière du matin

    private func runMorningLight(now: Date) async {
        var morning = state.morning
        let action = MorningLightRule.evaluate(now: now, settings: settings, verdict: outlook?.verdict(for: now, time: time),
                                               presence: host.presence.state, state: &morning, time: time)
        state.morning = morning
        guard let action else { return }
        let hue = host.hue
        switch action {
        case .turnOn(let roomId):
            let name = roomName(roomId)
            do {
                try await hue.setRoom(roomId, LightPatch(on: true))
                log(.morningLight, "\(name) : lumière allumée")
            } catch {
                log(.morningLight, "\(name) : lumière non allumée, \(error.localizedDescription)", failure: true)
            }
        case .turnOff(let roomId):
            let name = roomName(roomId)
            do {
                try await hue.setRoom(roomId, LightPatch(on: false))
                log(.morningLight, "\(name) : lumière éteinte")
            } catch {
                log(.morningLight, "\(name) : lumière non éteinte, \(error.localizedDescription)", failure: true)
            }
        case .skipped(let verdict):
            log(.morningLight, "Pas d'allumage aujourd'hui : \(verdict.label)")
        case .skippedAbsent:
            log(.morningLight, "Pas d'allumage : personne à la maison")
        case .offMissed(let roomId):
            log(.morningLight, "\(roomName(roomId)) : extinction non rattrapée (Totem était en veille)", failure: true)
        }
    }

    private func roomName(_ id: Room.ID) -> String {
        host.hue.room(id)?.name ?? "Pièce"
    }

    // MARK: Écran

    /// Bonne nuit et Invité ont leur propre écran (et Bonne nuit sa luminosité à 0) : le moteur n'y touche pas.
    var screenOwnedByMode: Bool {
        host.modes.isActive(.goodNight) || host.modes.isActive(.guest)
    }

    private func updateScreen(now: Date) {
        guard !screenOwnedByMode else { return }
        let router = host.router
        let settings = self.settings
        let lastInteraction = max(router.lastInteraction, blackoutLiftedAt)
        if BlackoutRule.shouldTurnBlack(presence: host.presence.state, enabled: settings.absenceBlackoutEnabled,
                                        isBlackout: router.isBlackout, absentSince: state.absentSince,
                                        lastInteraction: lastInteraction, now: now,
                                        relockMinutes: settings.blackoutRelockMinutes) {
            setBlackout(true, now: now)
            return
        }
        guard settings.screenBrightnessEnabled else {
            releaseBrightnessIfNeeded(day: settings.dayBrightness)
            return
        }
        curveHeldBrightness = true
        guard !router.isBlackout, let sun else { return }
        let target = BrightnessCurve.level(at: now, sun: sun, day: settings.dayBrightness, night: settings.nightBrightness,
                                           transitionMinutes: settings.brightnessTransitionMinutes)
        guard BrightnessCurve.shouldApply(target: target, lastApplied: lastAppliedBrightness) else { return }
        host.device.setBrightness(target)
        lastAppliedBrightness = target
    }

    private func releaseBrightnessIfNeeded(day: Double) {
        guard curveHeldBrightness else { return }
        curveHeldBrightness = false
        lastAppliedBrightness = nil
        if host.router.isBlackout {
            state.brightnessBeforeBlackout = day
        } else {
            host.device.setBrightness(day)
        }
        log(.brightness, "Luminosité qui suit le soleil coupée : écran remis à \(Int((day * 100).rounded())) %")
    }

    /// Cible de la courbe à l'instant, nil si la courbe est désactivée.
    func brightnessTarget(at date: Date) -> Double? {
        let settings = self.settings
        guard settings.screenBrightnessEnabled, let sun else { return nil }
        return BrightnessCurve.level(at: date, sun: sun, day: settings.dayBrightness, night: settings.nightBrightness,
                                     transitionMinutes: settings.brightnessTransitionMinutes)
    }

    private func setBlackout(_ on: Bool, now: Date) {
        let router = host.router
        if on {
            guard !router.isBlackout, !screenOwnedByMode else { return }
            if state.brightnessBeforeBlackout == nil { state.brightnessBeforeBlackout = host.device.brightness }
            router.isBlackout = true
            wasBlackout = true
            host.device.setBrightness(0)
            lastAppliedBrightness = nil
            log(.blackout, "Écran noir : maison vide")
        } else {
            guard router.isBlackout else { return }
            router.isBlackout = false
            wasBlackout = false
            blackoutLiftedAt = now
            restoreBrightness(now: now)
            log(.blackout, "Écran rallumé")
        }
    }

    private func restoreBrightness(now: Date) {
        lastAppliedBrightness = nil
        guard !screenOwnedByMode else { return }
        if let target = brightnessTarget(at: now) {
            host.device.setBrightness(target)
            lastAppliedBrightness = target
        } else if let before = state.brightnessBeforeBlackout {
            host.device.setBrightness(before)
        }
        state.brightnessBeforeBlackout = nil
    }

    // MARK: Batterie

    var plugStatus: PlugStatus {
        let hue = host.hue
        guard let id = hue.chargerPlugId else { return .notConfigured }
        guard hue.connection == .connected else { return .unavailable("Pont Hue non relié") }
        guard let light = hue.light(id) else { return .unavailable("Prise introuvable sur le pont") }
        guard light.isReachable else { return .unavailable("Prise injoignable") }
        return .ready(isOn: light.isOn)
    }

    private func runBattery(now: Date) async {
        let device = host.device
        let plug = plugStatus
        if let simulator = device as? any DevicePowerSimulating, case .ready(let isOn) = plug {
            simulator.simulateExternalPower(isOn)
        }
        let percent = ChargeRule.percent(device.batteryLevel)
        let plugged: Bool? = device.batteryState == .unknown ? nil : device.isCharging
        var charge = state.charge
        var decision = ChargeRule.decide(levelPercent: percent, isPluggedIn: plugged, plug: plug, settings: settings,
                                         state: &charge, now: now)
        if case .setPlug(let on) = decision, let plugId = host.hue.chargerPlugId {
            do {
                // Décision 004 : la prise se pilote par son id de lampe, jamais par une pièce.
                try await host.hue.setLight(plugId, LightPatch(on: on))
                if let simulator = device as? any DevicePowerSimulating { simulator.simulateExternalPower(on) }
                log(.battery, on ? "Prise du chargeur allumée à \(percent ?? 0)\u{00A0}%"
                                 : "Prise du chargeur coupée à \(percent ?? 0)\u{00A0}%")
                decision = .none
            } catch {
                Log.automations.error("Prise du chargeur : \(error.localizedDescription, privacy: .public)")
                decision = ChargeRule.commandFailed(state: &charge, now: now)
            }
        }
        state.charge = charge
        if case .alert(let alert) = decision {
            log(.battery, "\(alert.label) (\(percent ?? 0)\u{00A0}%)", failure: true)
            let plugName = host.hue.chargerPlugId.flatMap { host.hue.light($0)?.name }
            await send(AutomationMessages.chargeAlert(alert, percent: percent, plugName: plugName), rule: .battery)
        }
    }

    // MARK: Présence

    func handle(_ transition: PresenceTransition) async {
        let now = clock.now
        switch transition.to {
        case .absent: await departure(transition.event, now: now)
        case .present: await arrival(transition.event, now: now)
        case .unknown: break
        }
        save()
    }

    private func departure(_ event: PresenceEvent, now: Date) async {
        let settings = self.settings
        let hue = host.hue
        state.absentSince = event.createdAt
        guard ArrivalDepartureRules.isFresh(event, now: now) else {
            blackoutLiftedAt = now
            // Reçu en retard (veille, reconnexion) : la maison a pu changer depuis, on ne fait que noter l'absence.
            log(.departure, "Départ de \(FrenchFormat(time: time).clock(event.createdAt)) reçu en retard : rien n'est éteint")
            return
        }
        guard !host.modes.isActive(.guest) else {
            // Des invités restent : lampes, musique et écran sont à eux.
            log(.departure, "Départ en mode Invité : rien n'est éteint")
            return
        }
        log(.departure, "Départ (\(event.source.label))")
        if settings.departureLightsOff {
            if hue.connection == .connected {
                state.ambiance = ArrivalDepartureRules.ambiance(of: hue.lights, chargerId: hue.chargerPlugId, at: event.createdAt)
            }
            if hue.hasLightsToTurnOff {
                do {
                    try await host.house.allOff()
                    log(.departure, "Lampes éteintes, prise du chargeur gardée")
                } catch {
                    log(.departure, "Lampes non éteintes : \(error.localizedDescription)", failure: true)
                }
            }
        }
        if settings.departurePausesMusic {
            do {
                try await host.house.music(.pause)
            } catch MusicError.notAuthorized {
                // Musique jamais autorisée : rien ne joue, rien à mettre en pause ni à signaler à chaque départ.
            } catch {
                log(.departure, "Musique non mise en pause : \(error.localizedDescription)", failure: true)
            }
        }
        if settings.absenceBlackoutEnabled {
            setBlackout(true, now: now)
        }
        if settings.forgottenLightsEnabled {
            let delay = Double(max(1, settings.forgottenLightsDelayMinutes)) * 60
            state.forgottenCheckAt = max(now, event.createdAt.addingTimeInterval(delay))
        }
        await sendMorningReminder(event, now: now)
    }

    private func sendMorningReminder(_ event: PresenceEvent, now: Date) async {
        let settings = self.settings
        let today = time.startOfDay(now)
        guard settings.morningReminderEnabled, ArrivalDepartureRules.isFresh(event, now: now),
              ArrivalDepartureRules.isMorningDeparture(at: event.createdAt, settings: settings, time: time),
              state.reminderDay != today else { return }
        state.reminderDay = today
        let items = ArrivalDepartureRules.reminderItems(now: now, settings: settings, weather: host.weather.snapshot,
                                                nowcast: host.weather.nowcast, messages: host.messages.visibleMessages,
                                                time: time)
        guard !items.isEmpty else { return }
        await send(AutomationMessages.morningReminder(items), rule: .reminder)
        log(.reminder, "Pense-bête envoyé : \(items.count) élément\(items.count > 1 ? "s" : "")")
    }

    private func runForgottenCheck(now: Date) async {
        guard let at = state.forgottenCheckAt, now >= at else { return }
        state.forgottenCheckAt = nil
        let hue = host.hue
        guard settings.forgottenLightsEnabled, host.presence.state == .absent else { return }
        guard hue.connection == .connected else {
            log(.forgottenLights, "Lampes non vérifiées : pont Hue non relié", failure: true)
            return
        }
        let forgotten = ArrivalDepartureRules.forgottenLights(hue.lights, chargerId: hue.chargerPlugId)
        guard let message = NotificationMessages.forgottenLights(
            forgotten, shortcutName: host.settings.value.screens.allOffShortcutName) else { return }
        await send(message, rule: .forgottenLights)
        log(.forgottenLights, "Notification envoyée, encore allumées : \(forgotten.map(\.name).joined(separator: ", "))")
    }

    private func arrival(_ event: PresenceEvent, now: Date) async {
        let settings = self.settings
        let leftAt = state.absentSince
        state.absentSince = nil
        state.forgottenCheckAt = nil
        log(.arrival, "Arrivée (\(event.source.label))")
        sun = SunTimes.resolve(for: now, forecast: host.weather.snapshot?.daily ?? [],
                               coordinates: host.settings.value.weather.coordinates, time: time)
        setBlackout(false, now: now)
        let margin = Double(max(0, settings.arrivalDarkMarginMinutes)) * 60
        if settings.arrivalLightsEnabled, ArrivalDepartureRules.isFresh(event, now: now), let sun,
           sun.isDark(at: now, marginBeforeSunset: margin) {
            await turnOnArrivalLights(settings: settings)
        }
        let summary = ArrivalDepartureRules.arrivalSummary(now: now, leftAt: leftAt, messages: host.messages.visibleMessages,
                                                   events: host.calendar.events, format: FrenchFormat(time: time))
        // Le résumé cite messages et rendez-vous : affiché dans Totem, jamais écrit dans les journaux.
        arrivalSummary = summary
    }

    private func turnOnArrivalLights(settings: AutomationSettings) async {
        let hue = host.hue
        let rooms = ArrivalDepartureRules.arrivalRooms(settings: settings, rooms: hue.rooms)
        guard !rooms.isEmpty else {
            log(.arrival, "Aucune pièce d'arrivée trouvée", failure: true)
            return
        }
        let plan = ArrivalDepartureRules.arrivalLights(rooms: rooms, lights: hue.lights, ambiance: state.ambiance,
                                               restoreAmbiance: settings.arrivalRestoresAmbiance, chargerId: hue.chargerPlugId)
        var failed = false
        if let restore = plan.restore {
            do { try await hue.restore(restore) } catch { failed = true }
        }
        for roomId in plan.roomIdsToTurnOn {
            do { try await hue.setRoom(roomId, LightPatch(on: true)) } catch { failed = true }
        }
        let names = rooms.map(\.name).joined(separator: " et ")
        log(.arrival, failed ? "\(names) : certaines lampes n'ont pas répondu" : "\(names) : lumières allumées, soleil couché",
            failure: failed)
    }

    /// Démo et Réglages : vérification immédiate des lampes oubliées.
    func checkForgottenLightsNow() async {
        state.forgottenCheckAt = clock.now
        await runForgottenCheck(now: clock.now)
        save()
    }

    // MARK: Journal et envoi

    private func send(_ message: PushMessage, rule: AutomationRule) async {
        do {
            try await host.notifier.send(message)
        } catch {
            log(rule, "Notification non envoyée : \(error.localizedDescription)", failure: true)
        }
    }

    /// Les textes du journal ne citent que des noms de pièces et de lampes, des heures et des pourcentages.
    private func log(_ rule: AutomationRule, _ text: String, failure: Bool = false) {
        journal.add(AutomationLogEntry(date: clock.now, rule: rule, text: text, isFailure: failure))
        if failure {
            Log.automations.notice("\(rule.rawValue, privacy: .public) : \(text, privacy: .public)")
        } else {
            Log.automations.info("\(rule.rawValue, privacy: .public) : \(text, privacy: .public)")
        }
    }

    /// N'écrit que ce qui a changé : le tic passe chaque minute, la mémoire flash n'a pas à suivre.
    private func save() {
        do {
            if state != savedState {
                try store.save(state, key: Self.stateKey)
                savedState = state
            }
            if journal != savedJournal {
                try store.save(journal, key: Self.journalKey)
                savedJournal = journal
            }
        } catch {
            Log.automations.error("État des automatisations non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }
}
