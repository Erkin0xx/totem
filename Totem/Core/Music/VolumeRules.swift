import Foundation

/// Règles du volume général, exprimé de 0 à 1.
enum VolumeRules {
    /// VoiceOver règle le volume par pas de 5 %, calés sur la grille : 42 % monte à 45 % et descend à 40 %.
    static let accessibilitySteps = 20.0

    static func stepped(_ value: Double, up: Bool) -> Double {
        let position = clamped(value) * accessibilitySteps
        let target = up ? (position + 1e-6).rounded(.down) + 1 : (position - 1e-6).rounded(.up) - 1
        return clamped(target / accessibilitySteps)
    }

    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1, max(0, value))
    }

    /// Pourcentage entier lu par VoiceOver (0,42 donne 42).
    static func percent(_ value: Double) -> Int {
        Int(jsRound(clamped(value) * 100))
    }
}

/// Laisse passer au plus un envoi par intervalle (curseur de volume pendant le glissement).
struct ThrottleGate: Sendable {
    let interval: TimeInterval
    private var lastSent: Date?

    init(interval: TimeInterval) {
        self.interval = interval
    }

    mutating func shouldSend(at now: Date) -> Bool {
        if let lastSent, now.timeIntervalSince(lastSent) < interval { return false }
        lastSent = now
        return true
    }

    mutating func reset() {
        lastSent = nil
    }
}
