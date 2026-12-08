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

/// Calcul d'un temps de trajet : (secondes, mètres). Injectable pour les tests.
typealias TravelETA = @Sendable (Coordinates, Coordinates) async throws -> (TimeInterval, Double)

@MainActor
@Observable
final class LiveTravelTimeService: TravelTimeService {
    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.ok
    private(set) var estimates: [UUID: TravelEstimate] = [:]
    private(set) var status = FetchStatus.idle
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private let eta: TravelETA
    @ObservationIgnored private(set) var round = TravelTimeRound()
    @ObservationIgnored private var lastHome: Coordinates?
    @ObservationIgnored private var inFlight = false

    init(clock: any AppClock, eta: @escaping TravelETA = LiveTravelTimeService.mapKitETA) {
        self.clock = clock
        self.eta = eta
    }

    func refresh(from home: Coordinates, to destinations: [WazeDestination], force: Bool) async {
        guard !inFlight else { return }
        if lastHome != home {
            estimates = [:]
            round = TravelTimeRound()
        }
        let due = TravelTimePolicy.isDue(now: clock.now, round: round, destinations: destinations)
        guard force || due, !destinations.isEmpty else { return }
        inFlight = true
        defer { inFlight = false }
        lastHome = home
        round.lastRound = clock.now
        if estimates.isEmpty { status = .loading }

        var result: [UUID: TravelEstimate] = [:]
        var failures = 0
        var cancelled = false
        for destination in destinations.prefix(TravelTimePolicy.maxDestinations) {
            if Task.isCancelled {
                cancelled = true
                break
            }
            round.attemptedIds.insert(destination.id)
            do {
                let (seconds, meters) = try await eta(home, destination.coordinates)
                result[destination.id] = TravelEstimate(destinationId: destination.id, seconds: seconds,
                                                        distanceMeters: meters, computedAt: clock.now)
            } catch {
                if let previous = estimates[destination.id] { result[destination.id] = previous }
                if Task.isCancelled || error is CancellationError {
                    cancelled = true
                    break
                }
                failures += 1
                Log.trips.error("Temps de trajet MapKit en échec : \(error.localizedDescription, privacy: .public)")
            }
        }
        if cancelled {
            // Page quittée en cours de tour : on garde ce qui était connu, le tour sera refait.
            estimates.merge(result) { _, new in new }
            round.attemptedIds = Set(estimates.keys)
            round.lastRound = nil
            if status == .loading { status = .idle }
            return
        }
        estimates = result
        if failures == 0 {
            round.consecutiveFailures = 0
            health = .ok
            status = .loaded
        } else {
            round.consecutiveFailures += 1
            let text = "Temps de trajet indisponible pour \(failures) destination\(failures > 1 ? "s" : "")."
            health = .degraded(text)
            status = result.isEmpty ? .failed(text) : .stale(text)
        }
    }

    /// Estimation d'Apple Plans pour un départ maintenant : le trafic du moment est pris en compte.
    /// Annulable : la tâche annulée arrête la requête MapKit.
    nonisolated static func mapKitETA(from home: Coordinates, to target: Coordinates) async throws -> (TimeInterval, Double) {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: home.latitude, longitude: home.longitude)))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: target.latitude, longitude: target.longitude)))
        request.transportType = .automobile
        request.departureDate = Date()
        let call = ETACall(MKDirections(request: request))
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                call.start(continuation)
            }
        } onCancel: {
            call.cancel()
        }
    }
}

/// Une requête MapKit et sa continuation, reprise une seule fois : par la réponse, ou par
/// l'annulation (MapKit ne rappelle pas forcément après `cancel()`).
private final class ETACall: @unchecked Sendable {
    private let lock = NSLock()
    private let directions: MKDirections
    private var continuation: CheckedContinuation<(TimeInterval, Double), any Error>?
    private var isCancelled = false

    init(_ directions: MKDirections) {
        self.directions = directions
    }

    func start(_ continuation: CheckedContinuation<(TimeInterval, Double), any Error>) {
        let cancelledEarly = lock.withLock {
            self.continuation = continuation
            return isCancelled
        }
        guard !cancelledEarly else {
            finish(.failure(CancellationError()))
            return
        }
        // Rappel `@Sendable` : il ne doit pas hériter de l'isolement du MainActor.
        directions.calculateETA { @Sendable [self] response, error in
            if let response {
                finish(.success((response.expectedTravelTime, response.distance)))
            } else {
                finish(.failure(error ?? MKError(.unknown)))
            }
        }
    }

    func cancel() {
        lock.withLock { isCancelled = true }
        directions.cancel()
        finish(.failure(CancellationError()))
    }

    private func finish(_ result: Result<(TimeInterval, Double), any Error>) {
        let pending = lock.withLock {
            let value = continuation
            continuation = nil
            return value
        }
        pending?.resume(with: result)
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
