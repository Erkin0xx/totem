import Foundation

/// Throttle d'un curseur : au plus un envoi par intervalle, la dernière valeur n'est jamais perdue.
///
/// `call` envoie tout de suite si l'intervalle est écoulé et qu'aucun envoi n'est programmé ;
/// sinon garde la dernière valeur et programme son envoi à la fin de l'intervalle.
/// `flush` envoie la valeur retenue tout de suite (doigt relâché), `cancel` la jette.
@MainActor
final class HueThrottle<Value> {
    let interval: TimeInterval
    private let clock: any AppClock
    private let send: @MainActor (Value) -> Void
    private var lastSent: Date?
    private var pending: Value?
    private var timer: Task<Void, Never>?

    init(interval: TimeInterval = 0.25, clock: any AppClock, send: @escaping @MainActor (Value) -> Void) {
        self.interval = interval
        self.clock = clock
        self.send = send
    }

    var hasPending: Bool { pending != nil }

    func call(_ value: Value) {
        let now = clock.now
        let elapsed = lastSent.map { now.timeIntervalSince($0) } ?? .infinity
        if timer == nil, elapsed >= interval {
            pending = nil
            emit(value)
            return
        }
        pending = value
        guard timer == nil else { return }
        let wait = max(0, interval - elapsed)
        timer = Task { [weak self, clock] in
            try? await clock.sleep(for: .milliseconds(Int64((wait * 1000).rounded(.up))))
            guard !Task.isCancelled else { return }
            self?.fire()
        }
    }

    func flush() {
        timer?.cancel()
        timer = nil
        guard let value = pending else { return }
        pending = nil
        emit(value)
    }

    func cancel() {
        timer?.cancel()
        timer = nil
        pending = nil
    }

    private func fire() {
        timer = nil
        guard let value = pending else { return }
        pending = nil
        emit(value)
    }

    private func emit(_ value: Value) {
        lastSent = clock.now
        send(value)
    }
}
