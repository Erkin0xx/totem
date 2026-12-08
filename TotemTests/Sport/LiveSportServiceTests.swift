import Foundation
import Testing
@testable import Totem

@MainActor
struct LiveSportServiceTests {
    static let now = iso("2026-12-08T12:00:00Z")
    let clock = TestClock(LiveSportServiceTests.now)
    let store = InMemoryLocalStore()

    func makeService(_ transport: StubTransport, key: String? = "cle-test") -> LiveSportService {
        let secrets = InMemorySecretStore(key.map { [.apiSportsKey: $0] } ?? [:])
        let environment = ServiceEnvironment(clock: clock, time: .paris, secrets: secrets, store: store, http: transport, defaultMode: .live)
        return LiveSportService(environment: environment, schedules: false, userAgent: "Totem-test")
    }

    /// Jolpica répond le calendrier réel, une saison suivante vide ; API-Sports répond `rugby`.
    static func handler(rugby: @escaping @Sendable (URLRequest) -> (Int, String) = { _ in (200, SportFixtures.apiSportsGames) })
        -> StubTransport.Handler {
        { request in
            let url = request.url!.absoluteString
            if url.contains("api.jolpi.ca") {
                return url.contains("/current/") ? (200, SportFixtures.jolpicaCalendar) : (200, SportFixtures.jolpicaEmptyRace)
            }
            return rugby(request)
        }
    }

    static func isApiSports(_ request: URLRequest) -> Bool { request.url?.host == "v1.rugby.api-sports.io" }

    var ledger: ApiSportsLedger? { store.load(ApiSportsLedger.self, key: LiveSportService.ledgerKey) }

    @Test func nobodyLookingMeansNoCall() async {
        let transport = StubTransport(Self.handler())
        let service = makeService(transport)
        await service.refresh(attention: .none)
        #expect(transport.callCount == 0)
        #expect(service.health == .ok)
    }

    @Test func withoutKeyOnlyFormulaOneIsFetched() async {
        let transport = StubTransport(Self.handler())
        let service = makeService(transport, key: nil)
        await service.refresh(attention: .home)
        #expect(transport.requests.map { $0.url!.absoluteString } == ["https://api.jolpi.ca/ergast/f1/current/?limit=100"])
        #expect(transport.requests.first?.value(forHTTPHeaderField: "User-Agent") == "Totem-test")
        #expect(service.data.calendar?.races.count == 5)
        #expect(service.f1Status == .loaded)
        #expect(!service.isRugbyConfigured)
        guard case .notConfigured = service.health else {
            Issue.record("Attendu : clé à saisir, reçu \(service.health)")
            return
        }
    }

    @Test func homeFetchesBothTeamsOnceAndCountsEachCall() async {
        let transport = StubTransport(Self.handler())
        let service = makeService(transport)
        await service.refresh(attention: .home)
        let rugby = transport.requests.filter(Self.isApiSports)
        #expect(rugby.count == 2)
        #expect(rugby.allSatisfy { $0.value(forHTTPHeaderField: ApiSportsClient.keyHeader) == "cle-test" })
        #expect(rugby.map { $0.url!.query ?? "" } == ["season=2026&team=107", "season=2026&team=96"])
        #expect(ledger?.requests == 2)
        #expect(service.apiSportsUsedToday == 2)
        // Les matchs de la réponse archivée datent de 2024 : hors de la fenêtre gardée en cache.
        #expect(service.data.rugbyGames.isEmpty)
        #expect(service.rugbyStatus == .loaded)
        #expect(service.health == .ok)

        // Saison F1 finie : la suivante est cherchée une fois, puis plus rien jusqu'au lendemain.
        await service.refresh(attention: .home)
        #expect(transport.requests.filter(Self.isApiSports).count == 2)
        #expect(transport.requests.last?.url?.absoluteString == "https://api.jolpi.ca/ergast/f1/2027/?limit=100")
        let count = transport.callCount
        clock.advance(by: 3600)
        await service.refresh(attention: .home)
        #expect(transport.callCount == count)
    }

    @Test func liveScoreIsReadAgainEveryFiveMinutes() async throws {
        let kickoff = Self.now.addingTimeInterval(-20 * 60)
        var cache = SportCache()
        cache.calendar = SportTestData.calendar()
        cache.calendarFetchedAt = Self.now
        cache.nextSeasonCheckedAt = Self.now
        for team in RugbyFollow.teamIds { cache.teamsFetchedAt[String(team)] = Self.now }
        cache.rugbyGames = [SportTestData.game(id: 500, kickoff: kickoff)]
        try store.save(cache, key: LiveSportService.cacheKey)

        let body = SportFixtures.apiSportsGame(id: 500, kickoff: kickoff, status: "2H", home: 107, away: 103, homeScore: 17, awayScore: 10)
        let transport = StubTransport(Self.handler { _ in (200, body) })
        let service = makeService(transport)
        await service.refresh(attention: .home)
        #expect(transport.requests.map { $0.url!.query ?? "" } == ["id=500"])
        #expect(service.data.rugbyGames.first?.homeScore == 17)
        #expect(service.data.rugbyGames.first?.status.phase == .live)
        #expect(SportAgenda.homeContent(now: clock.now, calendar: service.data.calendar, games: service.data.rugbyGames, time: .paris)
            == .live(service.data.rugbyGames))

        clock.advance(by: 4 * 60)
        await service.refresh(attention: .home)
        #expect(transport.callCount == 1)
        clock.advance(by: 60)
        await service.refresh(attention: .home)
        #expect(transport.callCount == 2)
        #expect(ledger?.requests == 2)
    }

    @Test func dailyLimitStopsApiSportsUntilUtcMidnight() async {
        let transport = StubTransport(Self.handler { _ in (200, SportFixtures.apiSportsDailyLimit) })
        let service = makeService(transport)
        await service.refresh(attention: .home)
        #expect(transport.requests.filter(Self.isApiSports).count == 1)
        #expect(ledger?.used == ApiSportsBudget.dailyLimit)
        #expect(service.health == .degraded(ApiSportsProblem.dailyLimit.message))

        clock.advance(by: 3 * 3600)
        await service.refresh(attention: .sportPage)
        #expect(transport.requests.filter(Self.isApiSports).count == 1)

        transport.respond(Self.handler())
        clock.set(iso("2026-12-09T00:05:00Z"))
        await service.refresh(attention: .home)
        #expect(transport.requests.filter(Self.isApiSports).count == 3)
        #expect(service.health == .ok)
    }

    @Test func refusedKeyHaltsUntilTheKeyChanges() async throws {
        let transport = StubTransport(Self.handler { _ in (403, SportFixtures.apiSportsMissingKey) })
        let service = makeService(transport)
        await service.refresh(attention: .home)
        #expect(transport.requests.filter(Self.isApiSports).count == 1)
        guard case .unavailable = service.health else {
            Issue.record("Attendu : clé refusée, reçu \(service.health)")
            return
        }
        clock.advance(by: 3 * 3600)
        await service.refresh(attention: .home)
        #expect(transport.requests.filter(Self.isApiSports).count == 1)

        // Une nouvelle clé lève l'arrêt sans rendre les appels déjà comptés.
        transport.respond(Self.handler())
        let secrets = InMemorySecretStore([.apiSportsKey: "autre-cle"])
        let environment = ServiceEnvironment(clock: clock, time: .paris, secrets: secrets, store: store, http: transport, defaultMode: .live)
        let renewed = LiveSportService(environment: environment, schedules: false, userAgent: "Totem-test")
        await renewed.refresh(attention: .home)
        #expect(transport.requests.filter(Self.isApiSports).count == 3)
        #expect(ledger?.requests == 3)
        #expect(renewed.health == .ok)
    }

    @Test func spentBudgetIsNeverExceededAcrossRestarts() async throws {
        var spent = ApiSportsLedger()
        spent.day = ApiSportsBudget.utcDay(Self.now)
        spent.requests = ApiSportsBudget.usable
        try store.save(spent, key: LiveSportService.ledgerKey)
        var cache = SportCache()
        cache.rugbyGames = [SportTestData.game(id: 500, kickoff: Self.now.addingTimeInterval(-20 * 60))]
        try store.save(cache, key: LiveSportService.cacheKey)

        let transport = StubTransport(Self.handler())
        let service = makeService(transport)
        await service.refresh(attention: .sportPage)
        #expect(transport.requests.filter(Self.isApiSports).isEmpty)
        #expect(ledger?.requests == ApiSportsBudget.usable)

        let outcome = await service.testConnection()
        #expect(!outcome.success)
        #expect(transport.requests.filter(Self.isApiSports).isEmpty)
    }

    @Test func testButtonReadsTheAccountAndCountsTheCall() async {
        let transport = StubTransport(Self.handler { _ in (200, SportFixtures.apiSportsStatus) })
        let service = makeService(transport)
        let outcome = await service.testConnection()
        #expect(outcome.success)
        #expect(outcome.message == "Clé valide. Offre Free. 1 requêtes sur 100 utilisées aujourd'hui.")
        #expect(transport.requests.map { $0.url!.path } == ["/status"])
        #expect(ledger?.requests == 1)
    }

    @Test func cacheSurvivesARestart() async {
        let transport = StubTransport(Self.handler())
        let first = makeService(transport)
        await first.refresh(attention: .home)
        let calls = transport.callCount
        let second = makeService(transport)
        #expect(second.data.calendar == first.data.calendar)
        await second.refresh(attention: .home)
        #expect(transport.callCount == calls + 1)
        #expect(transport.requests.last?.url?.absoluteString == "https://api.jolpi.ca/ergast/f1/2027/?limit=100")
    }

    @Test func offlineKeepsTheCachedCalendar() async {
        let transport = StubTransport(Self.handler())
        let service = makeService(transport, key: nil)
        await service.refresh(attention: .home)
        transport.respond { _ in throw HTTPError.offline }
        clock.advance(by: 25 * 3600)
        await service.refresh(attention: .home)
        #expect(service.data.calendar?.season == 2026)
        #expect(service.f1Status == .stale(SportFetchError.offline.message))
    }
}
