import Foundation
@testable import Totem

/// Horloge manuelle : `sleep` attend qu'on avance le temps.
final class TestClock: AppClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ date: Date) {
        current = date
    }

    var now: Date { lock.withLock { current } }

    func advance(by interval: TimeInterval) {
        lock.withLock { current = current.addingTimeInterval(interval) }
    }

    func set(_ date: Date) {
        lock.withLock { current = date }
    }

    func sleep(for duration: Duration) async throws {
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        let target = now.addingTimeInterval(seconds)
        while now < target {
            try Task.checkCancellation()
            await Task.yield()
        }
    }
}

/// `2026-12-06T21:42:00+01:00` et autres instants de test.
func iso(_ text: String) -> Date {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = text.contains(".") ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
    guard let date = formatter.date(from: text) else { fatalError("Date de test illisible : \(text)") }
    return date
}
