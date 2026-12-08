import Foundation

enum GuestRules {
    static let exitCodeLength = 4
    static let sceneCount = 2

    /// Exactement quatre chiffres ASCII.
    static func isValidExitCode(_ code: String) -> Bool {
        code.count == exitCodeLength && code.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Ce que fait une demande d'activation venue de l'interface (Réglages, menu lune) : sans code de sortie,
    /// on envoie Erki le saisir plutôt que d'échouer en silence.
    static func activation(exitCode: String?) -> GuestActivation {
        validExitCode(exitCode) == nil ? .askForCode : .activate
    }

    /// Code de sortie utilisable : quatre chiffres, espaces autour ignorés. Tout autre code compte comme absent.
    static func validExitCode(_ code: String?) -> String? {
        guard let code = code?.trimmingCharacters(in: .whitespacesAndNewlines), isValidExitCode(code) else { return nil }
        return code
    }

    /// Les pages d'Erki (accueil, agenda, messages) sont cachées dès que le mode Invité est actif, rouvert ou
    /// affiché : elles ne doivent jamais apparaître entre deux écrans (Réglages ou Bonne nuit puis Invité),
    /// ni pendant les premières images d'une relance.
    static func hidesPages(screen: Screen?, isGuestActive: Bool, isRestoring: Bool) -> Bool {
        screen == .guest || isGuestActive || isRestoring
    }

    /// Scènes proposées aux invités : celles choisies dans les Réglages, dans leur ordre ; sans
    /// choix, les premières scènes du pont.
    static func scenes(_ all: [HueScene], chosenIds: [String]) -> [HueScene] {
        let chosen = chosenIds.compactMap { id in all.first { $0.id == id } }
        return Array((chosen.isEmpty ? all : chosen).prefix(sceneCount))
    }
}

enum GuestActivation: Equatable, Sendable {
    case activate
    /// Ouvrir les Réglages sur la section Mode invité, pour saisir le code.
    case askForCode
}

enum GuestModeError: LocalizedError, Equatable {
    case noExitCode

    var errorDescription: String? {
        switch self {
        case .noExitCode:
            "Mode Invité impossible sans code de sortie : règle-le dans Réglages, Mode invité."
        }
    }
}

/// Tentatives de sortie du mode Invité : trois essais libres, puis attente qui double à chaque
/// échec (30 s, 1 min, 2 min...) jusqu'à 15 min. Un code juste remet tout à zéro.
/// Persisté, pour qu'un redémarrage de l'app ne rende pas trois essais libres.
struct GuestExitGuard: Equatable, Sendable, Codable {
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

    private enum CodingKeys: String, CodingKey { case failures, lockedUntil }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        failures = max(0, c.value(.failures, default: 0))
        lockedUntil = c.value(.lockedUntil, default: nil)
    }

    /// Une attente lue sur disque ne dépasse jamais le plafond, même si l'horloge de l'iPad a reculé.
    func capped(at now: Date) -> GuestExitGuard {
        guard let lockedUntil, lockedUntil.timeIntervalSince(now) > Self.maxDelay else { return self }
        var copy = self
        copy.lockedUntil = now.addingTimeInterval(Self.maxDelay)
        return copy
    }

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
