import Foundation

/// Cadences d'envoi vers le pont.
///
/// Le pont Hue encaisse environ 10 commandes par seconde sur les lampes ; au-delà il en perd.
/// Une commande de groupe part en diffusion Zigbee vers les lampes du groupe : un même `grouped_light` ne
/// reçoit pas plus d'une commande par seconde (CDC 5.1), les commandes successives d'une même pièce fusionnent
/// en attendant. Deux groupes différents ne sont espacés que de 150 ms, pour ne pas saturer le pont sans faire
/// attendre une seconde pièce touchée juste après la première (moins de 500 ms, CDC 5.1).
enum HueCadence {
    static let light: TimeInterval = 0.1
    static let group: TimeInterval = 0.15
    static let sameGroup: TimeInterval = 1
    /// Attente au plus de la réponse d'une commande partie sur les mêmes lampes avant d'envoyer la suivante : deux
    /// requêtes en vol en même temps peuvent être traitées par le pont dans le désordre.
    static let answer: TimeInterval = 1
}

extension LightPatch {
    /// Vrai si ce patch, appliqué après `other`, en efface tout l'effet : une extinction efface tout, sinon chaque
    /// champ de `other` doit être repris (couleur et température comptent pour un seul champ).
    func covers(_ other: LightPatch) -> Bool {
        if on == false { return true }
        if other.on != nil, on == nil { return false }
        if other.brightness != nil, brightness == nil { return false }
        if other.colorHex != nil || other.mirek != nil, colorHex == nil, mirek == nil { return false }
        return true
    }
}

/// Fin d'une commande retirée de la file avant son départ parce qu'une commande plus récente la remplace
/// (pièce éteinte pendant que ses lampes attendaient, scène redemandée). Ce n'est pas un échec : rien à afficher.
struct HueCommandSuperseded: Error, Equatable {}

/// File de commandes vers le pont, à cadence limitée.
///
/// Deux voies partagent la file, chacune avec sa cadence (`Pace`) : les lampes et les groupes (pièces, scènes).
/// La file espace les **départs** de chaque voie (`attente = dernier départ + intervalle - maintenant`) : une
/// commande lente ne bloque pas la suivante et un échec n'arrête pas la file. Deux commandes de même
/// `spacingKey` sont en plus espacées de `sameKeyInterval` ; part d'abord la commande prête au plus tôt, la plus
/// ancienne à égalité, pour qu'un groupe qui attend sa seconde ne retienne pas les autres.
///
/// **Le dernier geste gagne** : une commande ne part jamais avant une commande plus ancienne qui touche une de
/// ses lampes (`scope`), et attend la réponse de celle-ci, au plus `HueCadence.answer`.
///
/// Une commande munie d'une clé qui attend encore son tour absorbe les suivantes de même clé
/// (curseur qu'on fait glisser) : une seule requête part, avec l'état le plus récent.
@MainActor
final class HueCommandLane {
    enum Channel: Hashable {
        case light
        case group
    }

    struct Pace {
        var interval: TimeInterval
        var sameKeyInterval: TimeInterval = 0
    }

    /// Ce qu'une commande touche. `key` : fusion ou remplacement ; `spacingKey` : seconde d'écart d'un même
    /// groupe ; `scope` : ids des lampes concernées, pour l'ordre ; `requests` : requêtes que la commande envoie sur
    /// sa voie, à la cadence de celle-ci (scène appliquée lampe par lampe) : elle en occupe autant de créneaux.
    struct Slot {
        var key: String?
        var channel: Channel = .group
        var spacingKey: String?
        var scope: Set<String> = []
        var requests = 1
    }

    private final class Entry {
        var slot: Slot
        var operation: @MainActor () async throws -> Void
        let payload: AnyObject?
        /// Ce que la commande produit (id d'une scène) : une commande identique qui la remplace la rejoint.
        var identity: String?
        var waiters: [CheckedContinuation<Void, any Error>] = []
        var startedAt: Date?

        init(slot: Slot, payload: AnyObject?, identity: String? = nil,
             operation: @escaping @MainActor () async throws -> Void) {
            self.slot = slot
            self.payload = payload
            self.identity = identity
            self.operation = operation
        }

        func finish(_ error: (any Error)?) {
            let waiters = self.waiters
            self.waiters = []
            for waiter in waiters {
                if let error { waiter.resume(throwing: error) } else { waiter.resume() }
            }
        }
    }

    private final class PayloadBox<Payload> {
        var value: Payload
        init(_ value: Payload) { self.value = value }
    }

    private let paces: [Channel: Pace]
    private let answerWait: TimeInterval
    private let clock: any AppClock
    private var queue: [Entry] = []
    private var running: [Entry] = []
    private var lastStart: [Channel: Date] = [:]
    private var lastStartByKey: [String: Date] = [:]
    private var worker: Task<Void, Never>?

    /// Nombre de commandes parties (tests et journal).
    private(set) var startedCount = 0

    init(paces: [Channel: Pace], answerWait: TimeInterval = HueCadence.answer, clock: any AppClock) {
        self.paces = paces
        self.answerWait = answerWait
        self.clock = clock
    }

    /// File à une seule cadence (les deux voies ont la même).
    convenience init(minInterval: TimeInterval, sameKeyInterval: TimeInterval = 0, clock: any AppClock) {
        let pace = Pace(interval: minInterval, sameKeyInterval: sameKeyInterval)
        self.init(paces: [.light: pace, .group: pace], clock: clock)
    }

    var pendingCount: Int { queue.count }

    /// Commande simple, sans fusion.
    func run(_ operation: @escaping @MainActor () async throws -> Void) async throws {
        try await run(Slot(), operation)
    }

    func run(_ slot: Slot, _ operation: @escaping @MainActor () async throws -> Void) async throws {
        try await enqueue(Entry(slot: slot, payload: nil, operation: operation))
    }

    /// Commande fusionnable : tant qu'elle attend, une commande de même clé fusionne son patch avec elle.
    func run(key: String, patch: LightPatch, perform: @escaping @MainActor (LightPatch) async throws -> Void) async throws {
        try await run(Slot(key: key, spacingKey: key), patch: patch, perform: perform)
    }

    func run(_ slot: Slot, patch: LightPatch, perform: @escaping @MainActor (LightPatch) async throws -> Void) async throws {
        if let key = slot.key, let entry = pendingEntry(key: key, scope: slot.scope),
           let box = entry.payload as? PayloadBox<LightPatch> {
            box.value = box.value.merged(with: patch)
            entry.slot.scope.formUnion(slot.scope)
            try await withCheckedThrowingContinuation { continuation in
                entry.waiters.append(continuation)
            }
            return
        }
        let box = PayloadBox(patch)
        try await enqueue(Entry(slot: slot, payload: box) { try await perform(box.value) })
    }

    /// Commande qui remplace celle de même clé encore en attente (scène d'une pièce) : l'ancienne se termine en
    /// `HueCommandSuperseded`, la nouvelle garde sa place dans la file. Si les deux ont la même `identity` (la même
    /// scène relancée d'ailleurs), l'ancienne n'est pas remplacée mais rejointe : ses appelants se terminent avec
    /// la nouvelle, au départ de la commande, car ce qu'ils voulaient part bien.
    func run(replacingKey key: String, identity: String? = nil,
             _ operation: @escaping @MainActor () async throws -> Void) async throws {
        try await run(replacing: Slot(key: key, spacingKey: key), identity: identity, operation)
    }

    func run(replacing slot: Slot, identity: String? = nil,
             _ operation: @escaping @MainActor () async throws -> Void) async throws {
        if let key = slot.key, let entry = pendingEntry(key: key, scope: slot.scope), entry.payload == nil {
            let joins = identity != nil && entry.identity == identity
            entry.operation = operation
            entry.identity = identity
            let scope = entry.slot.scope.union(slot.scope)
            entry.slot = slot
            entry.slot.scope = scope
            if !joins { entry.finish(HueCommandSuperseded()) }
            try await withCheckedThrowingContinuation { continuation in
                entry.waiters.append(continuation)
            }
            return
        }
        try await enqueue(Entry(slot: slot, payload: nil, identity: identity, operation: operation))
    }

    /// Retire de la file les commandes en attente de ces clés que `covered` juge entièrement couvertes par une
    /// commande plus récente (il reçoit la clé et le patch en attente, `nil` pour une commande sans patch). Elles se
    /// terminent en `HueCommandSuperseded` ; celles déjà parties ne sont pas rattrapées.
    func drop(keys: Set<String>, where covered: (String, LightPatch?) -> Bool = { _, _ in true }) {
        guard !keys.isEmpty else { return }
        let dropped = queue.filter { entry in
            guard let key = entry.slot.key, keys.contains(key) else { return false }
            return covered(key, (entry.payload as? PayloadBox<LightPatch>)?.value)
        }
        guard !dropped.isEmpty else { return }
        queue.removeAll { entry in dropped.contains { $0 === entry } }
        for entry in dropped { entry.finish(HueCommandSuperseded()) }
        // Une commande qui attendait derrière une commande retirée peut partir plus tôt.
        wake()
    }

    /// Abandonne les commandes en attente (arrêt du service).
    func cancelAll() {
        worker?.cancel()
        worker = nil
        let pending = queue
        queue = []
        for entry in pending { entry.finish(CancellationError()) }
    }

    /// Dernière commande en attente de cette clé, si rien de plus récent qui touche les mêmes lampes n'attend
    /// derrière elle : fusionner ferait sinon passer le nouveau geste avant un geste intermédiaire.
    private func pendingEntry(key: String, scope: Set<String>) -> Entry? {
        guard let index = queue.lastIndex(where: { $0.slot.key == key }) else { return nil }
        let entry = queue[index]
        let touched = scope.union(entry.slot.scope)
        guard !queue[(index + 1)...].contains(where: { !$0.slot.scope.isDisjoint(with: touched) }) else { return nil }
        return entry
    }

    private func enqueue(_ entry: Entry) async throws {
        try await withCheckedThrowingContinuation { continuation in
            entry.waiters.append(continuation)
            queue.append(entry)
            // La nouvelle venue peut être prête avant celle que le travailleur attend : il réévalue.
            wake()
        }
    }

    private func wake() {
        guard !queue.isEmpty else { return }
        worker?.cancel()
        worker = Task { [weak self] in
            await self?.drain()
        }
    }

    private func pace(_ channel: Channel) -> Pace {
        paces[channel] ?? Pace(interval: 0)
    }

    /// Instant de départ possible, ou `nil` tant qu'une commande plus ancienne sur les mêmes lampes attend.
    private func readyTime(at index: Int, now: Date) -> Date? {
        let entry = queue[index]
        let scope = entry.slot.scope
        if !scope.isEmpty, queue[..<index].contains(where: { !$0.slot.scope.isDisjoint(with: scope) }) { return nil }
        let pace = pace(entry.slot.channel)
        var ready = now
        if let last = lastStart[entry.slot.channel] { ready = max(ready, last.addingTimeInterval(pace.interval)) }
        if let key = entry.slot.spacingKey, let previous = lastStartByKey[key] {
            ready = max(ready, previous.addingTimeInterval(pace.sameKeyInterval))
        }
        if !scope.isEmpty {
            for flying in running where !flying.slot.scope.isDisjoint(with: scope) {
                guard let started = flying.startedAt else { continue }
                let spread = Double(max(0, flying.slot.requests - 1)) * self.pace(flying.slot.channel).interval
                ready = max(ready, started.addingTimeInterval(answerWait + spread))
            }
        }
        return ready
    }

    private func drain() async {
        while !Task.isCancelled, !queue.isEmpty {
            let now = clock.now
            var best: (index: Int, ready: Date)?
            for index in queue.indices {
                guard let ready = readyTime(at: index, now: now) else { continue }
                if best.map({ ready < $0.ready }) ?? true { best = (index, ready) }
            }
            // La plus ancienne n'a personne devant elle : `best` existe toujours.
            guard let best else { break }
            // `sleep(until:)` arrondit à la milliseconde inférieure : sans tolérance, on bouclerait sans dormir.
            if best.ready.timeIntervalSince(now) > 0.002 {
                do {
                    try await clock.sleep(until: best.ready)
                } catch {
                    return
                }
                continue
            }
            let entry = queue.remove(at: best.index)
            start(entry, at: now)
        }
        if !Task.isCancelled { worker = nil }
    }

    private func start(_ entry: Entry, at now: Date) {
        // Une commande de plusieurs requêtes occupe autant de créneaux de sa voie : la suivante part après la dernière.
        lastStart[entry.slot.channel] = now.addingTimeInterval(Double(max(1, entry.slot.requests) - 1)
                                                               * pace(entry.slot.channel).interval)
        if let key = entry.slot.spacingKey {
            let longest = paces.values.map(\.sameKeyInterval).max() ?? 0
            lastStartByKey = lastStartByKey.filter { now.timeIntervalSince($0.value) < longest }
            lastStartByKey[key] = now
        }
        entry.startedAt = now
        if !entry.slot.scope.isEmpty { running.append(entry) }
        startedCount += 1
        Task { [weak self] in
            do {
                try await entry.operation()
                entry.finish(nil)
            } catch {
                entry.finish(error)
            }
            guard let self else { return }
            self.running.removeAll { $0 === entry }
            // Les commandes qui attendaient sa réponse peuvent partir.
            self.wake()
        }
    }
}
