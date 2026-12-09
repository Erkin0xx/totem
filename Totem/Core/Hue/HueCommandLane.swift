import Foundation

/// Cadences d'envoi vers le pont.
///
/// Le pont Hue encaisse environ 10 commandes par seconde sur les lampes ; au-delà il en perd.
/// Une commande de groupe part en diffusion Zigbee vers toutes les lampes : Hue conseille au plus une par
/// seconde, tous groupes confondus (la référence web tenait 1000 ms). À 300 ms, « Tout allumer » sur cinq
/// pièces envoyait cinq diffusions en 1,2 s, au risque d'en perdre. Pour rester rapide, « Tout allumer » et
/// « Tout éteindre » passent lampe par lampe quand c'est plus court (`HueOffPlan`, `HueOnPlan`), et les tuiles
/// répondent tout de suite par l'état optimiste.
enum HueCadence {
    static let light: TimeInterval = 0.1
    static let group: TimeInterval = 1
    static let sameGroup: TimeInterval = 1
}

/// File de commandes vers le pont, à cadence limitée.
///
/// La file espace les **départs** (`attente = dernier départ + intervalle - maintenant`) : une commande
/// lente ne bloque pas la suivante et un échec n'arrête pas la file. Deux commandes de même clé sont en
/// plus espacées de `sameKeyInterval` ; part d'abord la commande prête au plus tôt, la plus ancienne à
/// égalité, pour qu'un groupe qui attend sa seconde ne retienne pas les autres.
/// Une commande munie d'une clé qui attend encore son tour absorbe les suivantes de même clé
/// (curseur qu'on fait glisser) : une seule requête part, avec l'état le plus récent.
@MainActor
final class HueCommandLane {
    private final class Entry {
        let key: String?
        let operation: @MainActor () async throws -> Void
        let payload: AnyObject?
        var waiters: [CheckedContinuation<Void, any Error>] = []

        init(key: String?, payload: AnyObject?, operation: @escaping @MainActor () async throws -> Void) {
            self.key = key
            self.payload = payload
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

    let minInterval: TimeInterval
    let sameKeyInterval: TimeInterval
    private let clock: any AppClock
    private var queue: [Entry] = []
    private var lastStart: Date?
    private var lastStartByKey: [String: Date] = [:]
    private var worker: Task<Void, Never>?

    /// Nombre de commandes parties (tests et journal).
    private(set) var startedCount = 0

    init(minInterval: TimeInterval, sameKeyInterval: TimeInterval = 0, clock: any AppClock) {
        self.minInterval = minInterval
        self.sameKeyInterval = sameKeyInterval
        self.clock = clock
    }

    var pendingCount: Int { queue.count }

    /// Commande simple, sans fusion.
    func run(_ operation: @escaping @MainActor () async throws -> Void) async throws {
        try await enqueue(Entry(key: nil, payload: nil, operation: operation))
    }

    /// Commande fusionnable : tant qu'elle attend, une commande de même clé fusionne son patch avec elle.
    func run(key: String, patch: LightPatch, perform: @escaping @MainActor (LightPatch) async throws -> Void) async throws {
        if let entry = queue.first(where: { $0.key == key }), let box = entry.payload as? PayloadBox<LightPatch> {
            box.value = box.value.merged(with: patch)
            try await withCheckedThrowingContinuation { continuation in
                entry.waiters.append(continuation)
            }
            return
        }
        let box = PayloadBox(patch)
        try await enqueue(Entry(key: key, payload: box) { try await perform(box.value) })
    }

    /// Abandonne les commandes en attente (arrêt du service).
    func cancelAll() {
        worker?.cancel()
        worker = nil
        let pending = queue
        queue = []
        for entry in pending { entry.finish(CancellationError()) }
    }

    private func enqueue(_ entry: Entry) async throws {
        try await withCheckedThrowingContinuation { continuation in
            entry.waiters.append(continuation)
            queue.append(entry)
            // La nouvelle venue peut être prête avant celle que le travailleur attend : il réévalue.
            worker?.cancel()
            worker = Task { [weak self] in
                await self?.drain()
            }
        }
    }

    private func readyTime(_ entry: Entry, now: Date) -> Date {
        var ready = now
        if let lastStart { ready = max(ready, lastStart.addingTimeInterval(minInterval)) }
        if let key = entry.key, let previous = lastStartByKey[key] {
            ready = max(ready, previous.addingTimeInterval(sameKeyInterval))
        }
        return ready
    }

    private func drain() async {
        while !Task.isCancelled, !queue.isEmpty {
            let now = clock.now
            var index = 0
            var ready = readyTime(queue[0], now: now)
            for candidate in queue.indices.dropFirst() {
                let time = readyTime(queue[candidate], now: now)
                if time < ready {
                    index = candidate
                    ready = time
                }
            }
            // `sleep(until:)` arrondit à la milliseconde inférieure : sans tolérance, on bouclerait sans dormir.
            if ready.timeIntervalSince(now) > 0.002 {
                do {
                    try await clock.sleep(until: ready)
                } catch {
                    return
                }
                continue
            }
            let entry = queue.remove(at: index)
            start(entry, at: now)
        }
        if !Task.isCancelled { worker = nil }
    }

    private func start(_ entry: Entry, at now: Date) {
        lastStart = now
        if let key = entry.key {
            lastStartByKey = lastStartByKey.filter { now.timeIntervalSince($0.value) < sameKeyInterval }
            lastStartByKey[key] = now
        }
        startedCount += 1
        Task {
            do {
                try await entry.operation()
                entry.finish(nil)
            } catch {
                entry.finish(error)
            }
        }
    }
}
