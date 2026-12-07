import Foundation

/// Horloge injectable. Nommée `AppClock` pour ne pas masquer le protocole `Clock` de la bibliothèque standard.
protocol AppClock: Sendable {
    var now: Date { get }
    func sleep(for duration: Duration) async throws
}

extension AppClock {
    func sleep(until date: Date) async throws {
        let interval = date.timeIntervalSince(now)
        guard interval > 0 else { return }
        try await sleep(for: .milliseconds(Int64(interval * 1000)))
    }
}

struct SystemClock: AppClock {
    var now: Date { Date() }

    func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}
