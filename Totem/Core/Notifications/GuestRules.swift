import Foundation

enum GuestRules {
    static let exitCodeLength = 4
    static let sceneCount = 2

    /// Exactement quatre chiffres ASCII.
    static func isValidExitCode(_ code: String) -> Bool {
        code.count == exitCodeLength && code.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Scènes proposées aux invités : celles choisies dans les Réglages, dans leur ordre ; sans
    /// choix, les premières scènes du pont.
    static func scenes(_ all: [HueScene], chosenIds: [String]) -> [HueScene] {
        let chosen = chosenIds.compactMap { id in all.first { $0.id == id } }
        return Array((chosen.isEmpty ? all : chosen).prefix(sceneCount))
    }
}

enum GuestModeError: LocalizedError, Equatable {
    case noExitCode

    var errorDescription: String? {
        switch self {
        case .noExitCode:
            "Mode Invité impossible sans code de sortie : règle-le dans Réglages, Wi-Fi invités."
        }
    }
}

/// Tentatives de sortie du mode Invité : trois essais libres, puis attente qui double à chaque
/// échec (30 s, 1 min, 2 min...) jusqu'à 15 min. Un code juste remet tout à zéro.
struct GuestExitGuard: Equatable, Sendable {
    static let freeAttempts = 3
    static let baseDelay: TimeInterval = 30
    static let maxDelay: TimeInterval = 15 * 60

    enum Outcome: Equatable, Sendable {
        case accepted
        case rejected(remainingAttempts: Int)
        case locked(until: Date)
    }

    private(set) var failures = 0
    private(set) var lockedUntil: Date?

    init() {}

    func lockRemaining(at now: Date) -> TimeInterval {
        guard let lockedUntil else { return 0 }
        return max(0, lockedUntil.timeIntervalSince(now))
    }

    /// `expected` nil ou vide : aucun code réglé, la sortie est libre.
    mutating func attempt(_ code: String, expected: String?, at now: Date) -> Outcome {
        if let lockedUntil, now < lockedUntil { return .locked(until: lockedUntil) }
        guard let expected, !expected.isEmpty, code != expected else {
            self = GuestExitGuard()
            return .accepted
        }
        failures += 1
        guard failures >= Self.freeAttempts else {
            return .rejected(remainingAttempts: Self.freeAttempts - failures)
        }
        let doublings = Double(failures - Self.freeAttempts)
        let delay = min(Self.maxDelay, Self.baseDelay * pow(2, doublings))
        let until = now.addingTimeInterval(delay)
        lockedUntil = until
        return .locked(until: until)
    }
}
