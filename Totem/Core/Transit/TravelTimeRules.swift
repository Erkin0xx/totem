import Foundation

/// Temps de trajet en voiture, trafic compris, de la maison vers une destination Waze.
struct TravelEstimate: Equatable, Sendable {
    var destinationId: UUID
    var seconds: TimeInterval
    var distanceMeters: Double?
    var computedAt: Date
}

enum TravelTimePolicy {
    /// MapKit limite les calculs par appareil : un tour toutes les 10 minutes suffit au trafic.
    static let refreshInterval: TimeInterval = 600
    /// Au-delà, on n'affiche plus l'estimation comme actuelle.
    static let staleAfter: TimeInterval = 1800
    /// Au plus autant de destinations calculées par tour.
    static let maxDestinations = 6

    /// Après un tour en échec : 2, puis 5, puis 10 minutes.
    static let retryDelays: [TimeInterval] = [120, 300, 600]

    static func retryDelay(failures: Int) -> TimeInterval {
        guard failures > 0 else { return 0 }
        return retryDelays[min(failures, retryDelays.count) - 1]
    }

    /// Vrai si un nouveau tour est dû. Après un échec, seul le délai de reprise compte, même pour
    /// une destination nouvelle ; sinon une destination jamais tentée, ou un dernier tour trop ancien.
    static func isDue(now: Date, round: TravelTimeRound, destinations: [WazeDestination]) -> Bool {
        guard !destinations.isEmpty else { return false }
        guard let last = round.lastRound else { return true }
        let elapsed = now.timeIntervalSince(last)
        if round.consecutiveFailures > 0 { return elapsed >= retryDelay(failures: round.consecutiveFailures) }
        let wanted = Set(destinations.prefix(maxDestinations).map(\.id))
        if !wanted.isSubset(of: round.attemptedIds) { return true }
        return elapsed >= refreshInterval
    }
}

/// Mémoire des tours de calcul : destinations tentées (réussies ou non) et échecs d'affilée.
struct TravelTimeRound: Equatable, Sendable {
    var lastRound: Date?
    var attemptedIds: Set<UUID> = []
    var consecutiveFailures = 0
}

enum TravelTimeFormat {
    /// « 12 min », « 1 h 05 », « 3 h ».
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        guard minutes >= 60 else { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(String(format: "%02d", rest))"
    }

    /// Heure d'arrivée si l'on part maintenant : « arrivée 18:42 ».
    static func arrival(_ seconds: TimeInterval, now: Date, format: FrenchFormat) -> String {
        "arrivée \(format.clock(now.addingTimeInterval(seconds)))"
    }

    /// Légende d'une estimation : l'heure d'arrivée si elle est fraîche, sinon le moment du calcul, pour que
    /// l'on sache de quand date le chiffre affiché : « calculé à 8:00 », « calculé hier à 8:00 »,
    /// « calculé le 6 décembre à 8:00 ».
    static func caption(_ estimate: TravelEstimate, now: Date, format: FrenchFormat) -> String {
        guard now.timeIntervalSince(estimate.computedAt) > TravelTimePolicy.staleAfter else {
            return arrival(estimate.seconds, now: now, format: format)
        }
        let clock = format.clock(estimate.computedAt)
        switch format.time.daysBetween(now, estimate.computedAt) {
        case 0: return "calculé à \(clock)"
        case -1: return "calculé hier à \(clock)"
        default: return "calculé le \(format.dayMonth(estimate.computedAt)) à \(clock)"
        }
    }

    /// « 12 km », « 850 m ».
    static func distance(_ meters: Double) -> String {
        if meters < 1000 { return "\(Int((meters / 50).rounded() * 50)) m" }
        return "\(Int((meters / 1000).rounded())) km"
    }
}
