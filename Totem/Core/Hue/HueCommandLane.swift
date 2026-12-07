import Foundation

/// File de commandes vers le pont, à cadence limitée.
///
/// Le pont Hue encaisse environ 10 commandes par seconde sur les lampes et 1 par seconde sur les
/// groupes ; au-delà il en perd. La file espace les **départs** (`attente = dernier départ + intervalle
/// - maintenant`) : une commande lente ne bloque pas la suivante et un échec n'arrête pas la file.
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
    private let clock: any AppClock
    private var queue: [Entry] = []
    private var lastStart: Date?
    private var worker: Task<Void, Never>?

    /// Nombre de commandes parties (tests et journal).
    private(set) var startedCount = 0

    init(minInterval: TimeInterval, clock: any AppClock) {
        self.minInterval = minInterval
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
            startWorkerIfNeeded()
        }
    }

    private func startWorkerIfNeeded() {
        guard worker == nil else { return }
        worker = Task { [weak self] in
            await self?.drain()
        }
    }

    private func drain() async {
        while let entry = queue.first {
            if let lastStart {
                let target = lastStart.addingTimeInterval(minInterval)
                if clock.now < target {
                    do {
                        try await clock.sleep(until: target)
                    } catch {
                        return
                    }
                }
            }
            guard queue.first === entry else { continue }
            queue.removeFirst()
            lastStart = clock.now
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
        worker = nil
    }
}
