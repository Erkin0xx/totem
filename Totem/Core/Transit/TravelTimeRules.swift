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

    /// Vrai si un nouveau tour est dû : jamais fait, trop ancien, ou liste des destinations changée.
    static func isDue(now: Date, lastRound: Date?, computedIds: Set<UUID>, destinations: [WazeDestination]) -> Bool {
        guard !destinations.isEmpty else { return false }
        let wanted = Set(destinations.prefix(maxDestinations).map(\.id))
        if !wanted.isSubset(of: computedIds) { return true }
        guard let lastRound else { return true }
        return now.timeIntervalSince(lastRound) >= refreshInterval
    }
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

    /// « 12 km », « 850 m ».
    static func distance(_ meters: Double) -> String {
        if meters < 1000 { return "\(Int((meters / 50).rounded() * 50)) m" }
        return "\(Int((meters / 1000).rounded())) km"
    }
}
