import Foundation

/// Ambiance cheminée côté lampes : photographie la pièce, lance l'effet feu ou bougie (ou un blanc
/// très chaud tamisé), puis rend l'éclairage d'avant à la fermeture. La prise du chargeur n'est jamais touchée.
@MainActor
@Observable
final class FireplaceSession {
    enum Phase: Equatable {
        case idle
        case starting
        case burning(String)
        /// Rien à allumer, ou Hue indisponible : l'écran reste, sans lampes.
        case unavailable(String)
    }

    private(set) var phase = Phase.idle
    /// Pris avant la première commande ; nil hors cheminée.
    private(set) var snapshot: LightSnapshot?
    private(set) var plan: FireplacePlan?

    @ObservationIgnored private let hue: @MainActor () -> any HueService
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let store: any LocalStore
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Restauration en cours (fermeture, ou reprise après un arrêt brutal) : une réouverture l'attend
    /// pour ne pas mêler deux instantanés.
    @ObservationIgnored private var ending: Task<Void, Never>?
    /// Change à chaque début et fin : une mise en route périmée n'envoie plus rien.
    @ObservationIgnored private var generation = 0
    /// Reprise au démarrage en attente du pont : relancée dès que Hue est relié.
    @ObservationIgnored private var awaitsBridge = false

    static let memoryKey = "fireplace-snapshot"
    /// Au-delà, un instantané oublié n'est plus rendu : la maison a vécu depuis.
    static let memoryMaxAge: TimeInterval = 3 * 3600
    /// Attente du pont au démarrage avant de rendre l'éclairage d'avant.
    static let relaunchConnectionWait: TimeInterval = 60

    init(hue: @escaping @MainActor () -> any HueService, settings: SettingsStore, store: any LocalStore,
         clock: any AppClock) {
        self.hue = hue
        self.settings = settings
        self.store = store
        self.clock = clock
    }

    var isActive: Bool { snapshot != nil || task != nil }

    /// Allume la cheminée. Relancé alors qu'elle brûle déjà : rien ne change, l'instantané d'origine est gardé.
    func begin() async {
        // Fermée pendant qu'on attendait la restauration précédente : on n'allume rien.
        let requested = generation
        if let ending { await ending.value }
        guard generation == requested, !Task.isCancelled, !isActive else { return }
        awaitsBridge = false
        let hue = hue()
        let settings = settings.value.ambiance
        guard hue.connection == .connected else {
            phase = .unavailable("Hue n'est pas relié : le feu brûle seulement à l'écran.")
            return
        }
        guard let room = FireplaceRules.room(preferredId: settings.fireplaceRoomId, rooms: hue.rooms) else {
            phase = .unavailable("Aucune pièce Hue trouvée.")
            return
        }
        let plan = FireplaceRules.plan(room: room, lights: hue.lights, chargerId: hue.chargerPlugId,
                                       brightness: settings.fireplaceBrightness)
        guard !plan.steps.isEmpty else {
            phase = .unavailable("\(room.name) : aucune lampe à allumer.")
            return
        }
        generation += 1
        let generation = generation
        let snapshot = hue.snapshot(plan.lightIds)
        self.snapshot = snapshot
        self.plan = plan
        remember(FireplaceMemory(snapshot: snapshot, effectLightIds: plan.effectLightIds, steps: plan.steps,
                                 savedAt: clock.now))
        phase = .starting
        Log.hue.info("Cheminée : \(plan.steps.count, privacy: .public) lampes dans \(room.name, privacy: .public)")
        task = Task { [weak self] in
            await self?.apply(plan, generation: generation)
        }
    }

    private func apply(_ plan: FireplacePlan, generation: Int) async {
        let hue = hue()
        var failures = 0
        for step in plan.steps {
            guard generation == self.generation else { return }
            do {
                try await hue.setLight(step.lightId, step.action.patch)
                if case .effect(let effect, _) = step.action {
                    guard generation == self.generation else { return }
                    try await hue.playEffect(effect, on: step.lightId)
                }
            } catch {
                failures += 1
                Log.hue.error("Cheminée : lampe \(step.lightId, privacy: .public) non réglée, \(error.localizedDescription, privacy: .public)")
            }
        }
        guard generation == self.generation else { return }
        task = nil
        phase = failures == plan.steps.count
            ? .unavailable("Les lampes n'ont pas répondu.")
            : .burning(FireplaceRules.summary(plan))
    }

    /// Éteint la cheminée. `restore` remet l'éclairage d'avant ; `release` coupe seulement les effets.
    func end(_ exit: FireplaceExit) async {
        generation += 1
        let running = task
        task = nil
        let snapshot = snapshot, plan = plan
        self.snapshot = nil
        self.plan = nil
        phase = .idle
        // Une restauration déjà en cours passe d'abord : deux fermetures rapprochées se suivent sans se croiser.
        let previous = ending
        let work = Task { [weak self] in
            await previous?.value
            await running?.value
            guard let self, let snapshot, let plan else { return }
            await self.putBack(snapshot, effectLightIds: plan.effectLightIds, exit: exit)
            self.store.remove(key: Self.memoryKey)
        }
        ending = work
        await work.value
        if ending == work { ending = nil }
    }

    /// Démarrage : rend l'éclairage d'avant si l'app a été tuée pendant le feu, aux seules lampes restées dans
    /// l'état de la cheminée. Le pont est attendu un moment ; s'il ne répond pas, la reprise repart dès que
    /// Hue est relié, dans la limite de `memoryMaxAge`.
    func restoreAfterRelaunch() async {
        guard ending == nil, !isActive, let memory = store.load(FireplaceMemory.self, key: Self.memoryKey) else { return }
        let work = Task { [weak self] in
            guard let self else { return }
            await self.recover(memory)
        }
        ending = work
        await work.value
        if ending == work { ending = nil }
    }

    private func recover(_ memory: FireplaceMemory) async {
        guard clock.now.timeIntervalSince(memory.savedAt) < Self.memoryMaxAge else {
            store.remove(key: Self.memoryKey)
            Log.hue.info("Cheminée : instantané trop ancien, oublié")
            return
        }
        let deadline = clock.now.addingTimeInterval(Self.relaunchConnectionWait)
        while !isBridgeReady {
            guard clock.now < deadline else {
                Log.hue.notice("Cheminée : pont injoignable au démarrage, reprise dès qu'il répond")
                awaitsBridge = true
                watchBridge()
                return
            }
            do { try await clock.sleep(for: .seconds(2)) } catch { return }
        }
        let burning = FireplaceRules.stillBurning(memory, lights: hue().lights)
        let skipped = memory.snapshot.states.count - burning.snapshot.states.count
        Log.hue.info("Cheminée interrompue par un arrêt de l'app : \(burning.snapshot.states.count, privacy: .public) lampes rendues, \(skipped, privacy: .public) laissées telles quelles")
        if !burning.snapshot.states.isEmpty {
            await putBack(burning.snapshot, effectLightIds: burning.effectLightIds, exit: .restore)
        }
        store.remove(key: Self.memoryKey)
    }

    private var isBridgeReady: Bool {
        hue().connection == .connected && !hue().lights.isEmpty
    }

    /// Suit la connexion du pont (et le remplacement du service Hue) jusqu'à ce qu'il réponde.
    private func watchBridge() {
        withObservationTracking {
            _ = isBridgeReady
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.awaitsBridge else { return }
                guard self.isBridgeReady else {
                    self.watchBridge()
                    return
                }
                self.awaitsBridge = false
                await self.restoreAfterRelaunch()
            }
        }
    }

    private func remember(_ memory: FireplaceMemory) {
        do {
            try store.save(memory, key: Self.memoryKey)
        } catch {
            Log.storage.error("Instantané de la cheminée non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }

    private func putBack(_ snapshot: LightSnapshot, effectLightIds: [Light.ID], exit: FireplaceExit) async {
        let hue = hue()
        // Coupé à part : `restore` ne touche pas à l'effet d'une lampe qui était éteinte avant la cheminée.
        for id in effectLightIds where hue.light(id)?.activeEffect != nil {
            do {
                try await hue.stopEffect(on: id)
            } catch {
                Log.hue.error("Cheminée : effet non arrêté sur \(id, privacy: .public)")
            }
        }
        guard exit == .restore else {
            Log.hue.info("Cheminée éteinte, lampes laissées au mode suivant")
            return
        }
        do {
            try await hue.restore(snapshot)
            Log.hue.info("Cheminée éteinte : \(snapshot.states.count, privacy: .public) lampes restaurées")
        } catch {
            Log.hue.error("Cheminée : restauration incomplète, \(error.localizedDescription, privacy: .public)")
        }
    }
}
