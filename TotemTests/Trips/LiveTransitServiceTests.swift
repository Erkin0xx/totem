import Foundation
import Testing
@testable import Totem

/// Fausse clé de test, jamais une vraie.
private let testKey = "cle-de-test-factice"

/// Transport qui retient les réponses jusqu'à `open()` : simule un appel encore en cours.
private final class GatedTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var recorded: [URLRequest] = []

    var requests: [URLRequest] { lock.withLock { recorded } }

    func open() {
        let pending = lock.withLock {
            isOpen = true
            defer { waiting = [] }
            return waiting
        }
        pending.forEach { $0.resume() }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        await withCheckedContinuation { continuation in
            let resumeNow = lock.withLock {
                recorded.append(request)
                if !isOpen { waiting.append(continuation) }
                return isOpen
            }
            if resumeNow { continuation.resume() }
        }
        let body = request.tisseoService == "messages.json" ? TisseoFixtures.messages : TisseoFixtures.schedules
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor
struct LiveTransitServiceTests {
    let clock = TestClock(TisseoFixtures.now)
    let store = InMemoryLocalStore()
    let secrets = InMemorySecretStore([.tisseoKey: testKey])

    /// Répond comme Tisséo selon le service appelé.
    private static func tisseo(status: Int = 200) -> StubTransport {
        StubTransport { request in
            guard status == 200 else { return (status, "No key provided") }
            switch request.tisseoService {
            case "stops_schedules.json": return (200, TisseoFixtures.schedules)
            case "messages.json": return (200, TisseoFixtures.messages)
            case "places.json": return (200, TisseoFixtures.places)
            default: return (404, "")
            }
        }
    }

    private func makeService(_ transport: any HTTPTransport, stops: [TransitStopChoice]? = nil) -> (LiveTransitService, SettingsStore) {
        let settings = SettingsStore(store: store)
        settings.value.trips.stops = stops ?? [TransitStopChoice(stop: TisseoFixtures.arenes)]
        let environment = ServiceEnvironment(clock: clock, time: .paris, secrets: secrets, store: store, http: transport,
                                             defaultMode: .live)
        return (LiveTransitService(environment: environment, settings: settings), settings)
    }

    @Test func withoutKeyNothingIsCalled() async {
        try? secrets.set(nil, for: .tisseoKey)
        let transport = Self.tisseo()
        let (service, _) = makeService(transport)
        await service.refresh(force: false)
        #expect(transport.callCount == 0)
        #expect(service.health == .notConfigured("Saisir la clé Tisséo dans Réglages, Trajets."))
        #expect(service.board == nil)
    }

    @Test func demoStopsAreNeverSentToTisseo() async {
        let transport = Self.tisseo()
        let (service, _) = makeService(transport, stops: DemoTransitData.defaultChoices)
        await service.refresh(force: false)
        #expect(transport.callCount == 0)
        #expect(service.health == .notConfigured("Choisir un arrêt dans Réglages, Trajets."))
    }

    @Test func firstRefreshCallsSchedulesThenMessages() async throws {
        let transport = Self.tisseo()
        let (service, _) = makeService(transport)
        await service.refresh(force: false)
        #expect(transport.requests.map(\.tisseoService) == ["stops_schedules.json", "messages.json"])
        let schedules = transport.requests[0]
        #expect(schedules.url?.host() == "api.tisseo.fr")
        #expect(schedules.tisseoQuery("stopsList") == "stop_area:SA_1520")
        #expect(schedules.tisseoQuery("timetableByArea") == "1")
        #expect(schedules.tisseoQuery("number") == "3")
        #expect(schedules.tisseoQuery("key") == testKey)
        let board = try #require(service.board)
        #expect(board.departures.count == 6)
        #expect(board.disruptions.count == 4)
        #expect(board.fetchedAt == clock.now)
        #expect(service.health == .ok)
        #expect(service.status == .loaded)
        #expect(service.requestsToday == 2)
    }

    @Test func respectsTheCadenceAndTheExpiration() async {
        let transport = Self.tisseo()
        let (service, _) = makeService(transport)
        await service.refresh(force: false)
        clock.advance(by: 30)
        await service.refresh(force: false)
        #expect(transport.callCount == 2)
        // 45 s par défaut, mais `expirationDate` vaut 8:01 : on attend jusque-là.
        clock.advance(by: 15)
        await service.refresh(force: false)
        #expect(transport.callCount == 2)
        clock.advance(by: 15)
        await service.refresh(force: false)
        #expect(transport.requests.map(\.tisseoService) == ["stops_schedules.json", "messages.json", "stops_schedules.json"])
    }

    @Test func changingStopsRefetchesAtOnce() async {
        let transport = Self.tisseo()
        let (service, settings) = makeService(transport)
        await service.refresh(force: false)
        settings.value.trips.stops.append(TransitStopChoice(stop: TransitStop(id: "stop_area:SA_1033", name: "Esquirol")))
        clock.advance(by: 5)
        await service.refresh(force: false)
        #expect(transport.callCount == 3)
        #expect(transport.requests.last?.tisseoQuery("stopsList") == "stop_area:SA_1520,stop_area:SA_1033")
    }

    @Test func refusedKeyStopsCallsUntilItChanges() async {
        let transport = Self.tisseo(status: 401)
        let (service, _) = makeService(transport)
        await service.refresh(force: false)
        #expect(transport.callCount == 1)
        #expect(service.health == .unavailable(TisseoError.unauthorized.message))
        #expect(service.status == .failed(TisseoError.unauthorized.message))
        clock.advance(by: 3600)
        await service.refresh(force: true)
        #expect(transport.callCount == 1)

        try? secrets.set("nouvelle-cle-factice", for: .tisseoKey)
        transport.respond { request in
            request.tisseoService == "messages.json" ? (200, TisseoFixtures.messages) : (200, TisseoFixtures.schedules)
        }
        await service.refresh(force: true)
        #expect(transport.callCount == 3)
        #expect(service.health == .ok)
    }

    @Test func serverErrorKeepsTheLastBoardAndBacksOff() async {
        let transport = Self.tisseo()
        let (service, _) = makeService(transport)
        await service.refresh(force: false)
        transport.respond { _ in (503, "") }
        clock.advance(by: 60)
        await service.refresh(force: false)
        #expect(transport.callCount == 3)
        #expect(service.board?.departures.count == 6)
        #expect(service.status == .stale(TisseoError.server(503).message))
        clock.advance(by: 30)
        await service.refresh(force: false)
        #expect(transport.callCount == 3)
        clock.advance(by: 30)
        await service.refresh(force: false)
        #expect(transport.callCount == 4)
    }

    @Test func dailyCapIsShared() async {
        var ledger = TransitRequestLedger()
        ledger.roll(today: TimeContext.paris.startOfDay(clock.now))
        ledger.requests = TransitPolicy.dailyRequestCap
        try? store.save(ledger, key: LiveTransitService.ledgerKey)
        let transport = Self.tisseo()
        let (service, _) = makeService(transport)
        await service.refresh(force: false)
        #expect(transport.callCount == 0)
        #expect(service.health == .unavailable(TisseoError.dailyLimit.message))
        clock.advance(by: 86_400)
        await service.refresh(force: true)
        #expect(transport.callCount == 2)
    }

    @Test func searchAndRoutes() async throws {
        let transport = Self.tisseo()
        let (service, _) = makeService(transport)
        await #expect(throws: TisseoError.searchTooShort) { try await service.searchStops("je") }
        #expect(transport.callCount == 0)
        let stops = try await service.searchStops("esqu")
        #expect(stops.map(\.name) == ["Esquirol", "Esquirol Mairie"])
        #expect(transport.requests.last?.tisseoQuery("term") == "esqu")
        #expect(transport.requests.last?.tisseoQuery("displayOnlyStopAreas") == "1")
        let routes = try await service.routes(at: TisseoFixtures.arenes)
        #expect(routes.count == 3)
        #expect(transport.requests.last?.tisseoQuery("stopAreaId") == "stop_area:SA_1520")
        #expect(transport.requests.last?.tisseoQuery("number") == "1")
    }

    @Test func testConnectionMakesOneCall() async {
        let transport = Self.tisseo()
        let (service, _) = makeService(transport)
        let outcome = await service.testConnection()
        #expect(outcome == TransitTestOutcome(success: true, message: "Clé acceptée par Tisséo, 4 messages réseau en cours."))
        #expect(transport.requests.map(\.tisseoService) == ["messages.json"])

        let refused = Self.tisseo(status: 403)
        let (other, _) = makeService(refused)
        #expect(await other.testConnection() == TransitTestOutcome(success: false, message: TisseoError.unauthorized.message))
    }

    @Test func demoServiceShowsArenesByDefault() async throws {
        let settings = SettingsStore(store: store)
        let demo = DemoTransitService(clock: clock, time: .paris, settings: settings)
        #expect(demo.choices.map(\.stop.name) == ["Arènes"])
        #expect(demo.board?.departures.isEmpty == false)
        #expect(try await demo.searchStops("jaur").map(\.name) == ["Jean Jaurès"])
        settings.value.trips.stops = [TransitStopChoice(stop: DemoTransitData.stops[1])]
        await demo.refresh(force: false)
        #expect(demo.board?.departures.allSatisfy { $0.stopName == "Jean Jaurès" } == true)
    }

    @Test func settingsReconfigureWithoutNetworkAndRevealTheHomeCard() async {
        try? secrets.set(nil, for: .tisseoKey)
        let transport = Self.tisseo()
        let (service, settings) = makeService(transport, stops: [])
        #expect(!TransitDisplayRules.showsHomeCard(health: service.health, choices: service.choices))

        try? secrets.set(testKey, for: .tisseoKey)
        service.reconfigure()
        #expect(service.health == .notConfigured("Choisir un arrêt dans Réglages, Trajets."))
        #expect(!TransitDisplayRules.showsHomeCard(health: service.health, choices: service.choices))

        settings.value.trips.stops = [TransitStopChoice(stop: TisseoFixtures.arenes)]
        service.reconfigure()
        #expect(service.health == .loading)
        #expect(TransitDisplayRules.showsHomeCard(health: service.health, choices: service.choices))
        #expect(transport.callCount == 0)

        // La carte, maintenant affichée, lance son rafraîchissement : le premier appel part.
        await service.refresh(force: false, minimumInterval: TransitPolicy.homeInterval)
        #expect(transport.callCount == 2)
        #expect(service.health == .ok)

        settings.value.trips.stops = []
        service.reconfigure()
        #expect(!TransitDisplayRules.showsHomeCard(health: service.health, choices: service.choices))
    }

    @Test func reconfigureLiftsTheFailureBackoff() async {
        let transport = Self.tisseo()
        let (service, settings) = makeService(transport)
        transport.respond { _ in (503, "") }
        await service.refresh(force: false)
        #expect(transport.callCount == 1)
        settings.value.trips.stops.append(TransitStopChoice(stop: TransitStop(id: "stop_area:SA_1033", name: "Esquirol")))
        service.reconfigure()
        transport.respond { request in
            request.tisseoService == "messages.json" ? (200, TisseoFixtures.messages) : (200, TisseoFixtures.schedules)
        }
        await service.refresh(force: false)
        #expect(transport.callCount == 3)
    }

    @Test func forcePressedDuringARefreshRunsOnceMore() async {
        let transport = GatedTransport()
        let (service, _) = makeService(transport)
        let first = Task { await service.refresh(force: false) }
        while transport.requests.isEmpty { await Task.yield() }
        let second = Task { await service.refresh(force: true) }
        let third = Task { await service.refresh(force: true) }
        for _ in 0..<20 { await Task.yield() }
        transport.open()
        await first.value
        await second.value
        await third.value
        // Premier tour : passages et messages ; un seul tour forcé de plus : passages seuls.
        #expect(transport.requests.map(\.tisseoService) == ["stops_schedules.json", "messages.json", "stops_schedules.json"])
    }

    @Test func plusSignsAreEncoded() async throws {
        let transport = Self.tisseo()
        let (service, _) = makeService(transport)
        _ = try await service.searchStops("Saint+Agne")
        let url = try #require(transport.requests.last?.url?.absoluteString)
        #expect(url.contains("term=Saint%2BAgne"))
        #expect(transport.requests.last?.tisseoQuery("term") == "Saint+Agne")
    }
}
