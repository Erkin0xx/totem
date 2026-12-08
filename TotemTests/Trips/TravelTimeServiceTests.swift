import Foundation
import Testing
@testable import Totem

/// Faux calcul MapKit : réussit, échoue ou attend d'être annulé.
private final class FakeETA: @unchecked Sendable {
    enum Behavior { case succeed, fail, waitForCancellation }

    private let lock = NSLock()
    private var behavior: Behavior
    private var calls = 0

    init(_ behavior: Behavior) {
        self.behavior = behavior
    }

    var callCount: Int { lock.withLock { calls } }

    func set(_ behavior: Behavior) {
        lock.withLock { self.behavior = behavior }
    }

    func callAsFunction(_ from: Coordinates, _ to: Coordinates) async throws -> (TimeInterval, Double) {
        let current = lock.withLock {
            calls += 1
            return behavior
        }
        switch current {
        case .succeed: return (1200, 15_000)
        case .fail: throw URLError(.notConnectedToInternet)
        case .waitForCancellation:
            while true {
                try Task.checkCancellation()
                await Task.yield()
            }
        }
    }
}

@MainActor
struct TravelTimeServiceTests {
    let clock = TestClock(TisseoFixtures.now)
    let home = Coordinates.defaultHome
    let office = WazeDestination(name: "Bureau", coordinates: Coordinates(latitude: 43.56, longitude: 1.47))
    let limoges = WazeDestination(name: "Limoges", coordinates: Coordinates(latitude: 45.83, longitude: 1.26))

    private func makeService(_ fake: FakeETA) -> LiveTravelTimeService {
        LiveTravelTimeService(clock: clock, eta: { try await fake($0, $1) })
    }

    @Test func successThenTenMinutes() async {
        let fake = FakeETA(.succeed)
        let service = makeService(fake)
        await service.refresh(from: home, to: [office], force: false)
        #expect(service.estimates[office.id]?.seconds == 1200)
        #expect(service.status == .loaded)
        clock.advance(by: 599)
        await service.refresh(from: home, to: [office], force: false)
        #expect(fake.callCount == 1)
        clock.advance(by: 1)
        await service.refresh(from: home, to: [office], force: false)
        #expect(fake.callCount == 2)
    }

    @Test func failedDestinationIsNotRetriedAtOnce() async {
        let fake = FakeETA(.fail)
        let service = makeService(fake)
        await service.refresh(from: home, to: [office], force: false)
        #expect(fake.callCount == 1)
        #expect(service.round.attemptedIds == [office.id])
        #expect(service.round.consecutiveFailures == 1)
        #expect(service.status == .failed("Temps de trajet indisponible pour 1 destination."))
        // Avant, une destination sans estimation relançait un tour à chaque passage de la boucle.
        clock.advance(by: 60)
        await service.refresh(from: home, to: [office], force: false)
        #expect(fake.callCount == 1)
        clock.advance(by: 60)
        await service.refresh(from: home, to: [office], force: false)
        #expect(fake.callCount == 2)
        #expect(service.round.consecutiveFailures == 2)
        clock.advance(by: 299)
        await service.refresh(from: home, to: [office], force: false)
        #expect(fake.callCount == 2)
        clock.advance(by: 1)
        fake.set(.succeed)
        await service.refresh(from: home, to: [office], force: false)
        #expect(fake.callCount == 3)
        #expect(service.round.consecutiveFailures == 0)
        #expect(service.health == .ok)
    }

    @Test func cancellationStopsTheRoundAndKeepsItDue() async {
        let fake = FakeETA(.waitForCancellation)
        let service = makeService(fake)
        let round = Task { await service.refresh(from: home, to: [office, limoges], force: false) }
        while fake.callCount == 0 { await Task.yield() }
        round.cancel()
        await round.value
        #expect(fake.callCount == 1)
        #expect(service.round.consecutiveFailures == 0)
        #expect(service.round.lastRound == nil)
        #expect(service.status == .idle)
        fake.set(.succeed)
        await service.refresh(from: home, to: [office, limoges], force: false)
        #expect(fake.callCount == 3)
        #expect(service.estimates.count == 2)
    }

    @Test func movingHomeStartsOver() async {
        let fake = FakeETA(.succeed)
        let service = makeService(fake)
        await service.refresh(from: home, to: [office], force: false)
        await service.refresh(from: Coordinates(latitude: 43.6, longitude: 1.44), to: [office], force: false)
        #expect(fake.callCount == 2)
    }
}
