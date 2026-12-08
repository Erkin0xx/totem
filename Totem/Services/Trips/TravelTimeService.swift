import Foundation
import MapKit

/// Temps de trajet en voiture, trafic compris, vers les destinations Waze. Comme Tisséo, le
/// service ne se réveille pas seul : la page Trajets l'appelle tant qu'elle est affichée.
@MainActor
protocol TravelTimeService: TotemService {
    var estimates: [UUID: TravelEstimate] { get }
    var status: FetchStatus { get }
    /// Recalcule si un tour est dû (voir `TravelTimePolicy`) ou si `force`.
    func refresh(from home: Coordinates, to destinations: [WazeDestination], force: Bool) async
}

@MainActor
@Observable
final class DemoTravelTimeService: TravelTimeService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var estimates: [UUID: TravelEstimate] = [:]
    private(set) var status = FetchStatus.idle
    private let clock: any AppClock

    init(clock: any AppClock) {
        self.clock = clock
    }

    /// Vol d'oiseau majoré de 30 %, à 55 km/h de moyenne en ville et 95 km/h au-delà de 40 km.
    func refresh(from home: Coordinates, to destinations: [WazeDestination], force: Bool) async {
        let origin = CLLocation(latitude: home.latitude, longitude: home.longitude)
        var result: [UUID: TravelEstimate] = [:]
        for destination in destinations.prefix(TravelTimePolicy.maxDestinations) {
            let target = CLLocation(latitude: destination.coordinates.latitude, longitude: destination.coordinates.longitude)
            let meters = origin.distance(from: target) * 1.3
            let speed = meters > 40_000 ? 95.0 : 55.0
            let seconds = max(240, meters / 1000 / speed * 3600)
            result[destination.id] = TravelEstimate(destinationId: destination.id, seconds: seconds,
                                                    distanceMeters: meters, computedAt: clock.now)
        }
        estimates = result
        status = .loaded
    }
}

@MainActor
@Observable
final class LiveTravelTimeService: TravelTimeService {
    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.ok
    private(set) var estimates: [UUID: TravelEstimate] = [:]
    private(set) var status = FetchStatus.idle
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private var lastRound: Date?
    @ObservationIgnored private var lastHome: Coordinates?
    @ObservationIgnored private var inFlight = false

    init(clock: any AppClock) {
        self.clock = clock
    }

    func refresh(from home: Coordinates, to destinations: [WazeDestination], force: Bool) async {
        guard !inFlight else { return }
        if lastHome != home {
            estimates = [:]
            lastRound = nil
        }
        let due = TravelTimePolicy.isDue(now: clock.now, lastRound: lastRound, computedIds: Set(estimates.keys),
                                         destinations: destinations)
        guard force || due, !destinations.isEmpty else { return }
        inFlight = true
        defer { inFlight = false }
        lastHome = home
        lastRound = clock.now
        if estimates.isEmpty { status = .loading }

        var result: [UUID: TravelEstimate] = [:]
        var failures = 0
        for destination in destinations.prefix(TravelTimePolicy.maxDestinations) {
            do {
                let (seconds, meters) = try await Self.eta(from: home, to: destination.coordinates)
                result[destination.id] = TravelEstimate(destinationId: destination.id, seconds: seconds,
                                                        distanceMeters: meters, computedAt: clock.now)
            } catch {
                failures += 1
                if let previous = estimates[destination.id] { result[destination.id] = previous }
                Log.trips.error("Temps de trajet MapKit en échec : \(error.localizedDescription, privacy: .public)")
            }
        }
        estimates = result
        if failures == 0 {
            health = .ok
            status = .loaded
        } else {
            let text = "Temps de trajet indisponible pour \(failures) destination\(failures > 1 ? "s" : "")."
            health = .degraded(text)
            status = result.isEmpty ? .failed(text) : .stale(text)
        }
    }

    /// Estimation d'Apple Plans pour un départ maintenant : le trafic du moment est pris en compte.
    private static func eta(from home: Coordinates, to target: Coordinates) async throws -> (TimeInterval, Double) {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: home.latitude, longitude: home.longitude)))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: target.latitude, longitude: target.longitude)))
        request.transportType = .automobile
        request.departureDate = Date()
        let directions = MKDirections(request: request)
        // Rappel déclaré `@Sendable` : il ne doit pas hériter de l'isolement du MainActor, au cas
        // où MapKit le rappellerait hors du fil principal.
        let result: (TimeInterval, Double) = try await withCheckedThrowingContinuation { continuation in
            directions.calculateETA { @Sendable response, error in
                if let response {
                    continuation.resume(returning: (response.expectedTravelTime, response.distance))
                } else {
                    continuation.resume(throwing: error ?? MKError(.unknown))
                }
            }
        }
        withExtendedLifetime(directions) {}
        return result
    }
}

@MainActor
enum TravelTimeServiceFactory {
    static func make(mode: ServiceMode, environment: ServiceEnvironment) -> any TravelTimeService {
        switch mode {
        case .live: LiveTravelTimeService(clock: environment.clock)
        case .demo: DemoTravelTimeService(clock: environment.clock)
        }
    }
}
