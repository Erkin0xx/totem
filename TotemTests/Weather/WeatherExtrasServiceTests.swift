import CoreGraphics
import Foundation
import Testing
@testable import Totem

@MainActor
struct WeatherExtrasServiceTests {
    typealias F = WeatherExtrasFixtures

    let clock = TestClock(WeatherExtrasFixtures.now)
    let store = InMemoryLocalStore()

    static func radarHandler(status: Int = 200) -> StubTransport.Handler {
        { request in
            if request.url == RainViewer.catalogURL { return (status, F.catalog) }
            return (status, "png")
        }
    }

    static func openMeteoHandler(status: Int = 200) -> StubTransport.Handler {
        { request in
            let url = request.url!
            if url.absoluteString.hasPrefix(OpenMeteoGeocoding.endpoint) { return (status, F.geocoding) }
            let latitude = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "latitude" }
            return (status, latitude?.value?.contains(",") == true ? F.multiForecast : F.singleForecast)
        }
    }

    func frame() -> RadarFrame {
        RadarFrame(time: F.latestFrame, path: "/v2/radar/aa357df6ac7b", isForecast: false)
    }

    // MARK: Radar

    @Test func radarCatalogIsNeverReadWhileHidden() async {
        let transport = StubTransport(Self.radarHandler())
        let service = LiveRadarService(transport: transport, clock: clock)
        await service.refresh(isVisible: false, force: true)
        #expect(transport.callCount == 0)
        #expect(service.catalog == nil)
        #expect(service.status == .idle)
    }

    @Test func radarCatalogIsCachedTenMinutes() async {
        let transport = StubTransport(Self.radarHandler())
        let service = LiveRadarService(transport: transport, clock: clock)
        await service.refresh(isVisible: true, force: false)
        #expect(transport.callCount == 1)
        #expect(transport.requests.first?.url == RainViewer.catalogURL)
        #expect(transport.requests.first?.timeoutInterval == RainViewer.requestTimeout)
        #expect(service.catalog?.past.count == 13)
        #expect(service.status == .loaded)
        #expect(service.health == .ok)

        clock.advance(by: RadarRefreshPolicy.catalogTTL - 1)
        await service.refresh(isVisible: true, force: false)
        #expect(transport.callCount == 1)
        clock.advance(by: 1)
        await service.refresh(isVisible: true, force: false)
        #expect(transport.callCount == 2)
        #expect(service.catalog?.fetchedAt == clock.now)
    }

    @Test func concurrentRefreshesShareOneCall() async {
        let transport = StubTransport(Self.radarHandler())
        let service = LiveRadarService(transport: transport, clock: clock)
        async let first: Void = service.refresh(isVisible: true, force: true)
        async let second: Void = service.refresh(isVisible: true, force: true)
        _ = await (first, second)
        #expect(transport.callCount == 1)
    }

    @Test func radarFailureKeepsTheLastCatalogAndWaitsAMinute() async {
        let transport = StubTransport(Self.radarHandler())
        let service = LiveRadarService(transport: transport, clock: clock)
        await service.refresh(isVisible: true, force: false)
        transport.respond(Self.radarHandler(status: 503))
        clock.advance(by: RadarRefreshPolicy.catalogTTL)
        await service.refresh(isVisible: true, force: false)
        #expect(transport.callCount == 2)
        #expect(service.catalog?.fetchedAt == F.now)
        #expect(service.status == .stale(HTTPError.status(503, nil).localizedDescription))
        #expect(service.health == .degraded("Radar hors ligne."))
        #expect(service.retryAt == clock.now.addingTimeInterval(RadarRefreshPolicy.failureBackoff))

        clock.advance(by: 30)
        await service.refresh(isVisible: true, force: true)
        #expect(transport.callCount == 2)
        clock.advance(by: 30)
        transport.respond(Self.radarHandler())
        await service.refresh(isVisible: true, force: false)
        #expect(transport.callCount == 3)
        #expect(service.status == .loaded)
    }

    @Test func radarFailureWithoutCatalogIsUnavailable() async {
        let transport = StubTransport { _ in (200, "{}") }
        let service = LiveRadarService(transport: transport, clock: clock)
        await service.refresh(isVisible: true, force: false)
        let message = RadarParseError.incomplete.localizedDescription
        #expect(service.status == .failed(message))
        #expect(service.health == .unavailable(message))
    }

    // MARK: Tuiles

    @Test func tilesAreDownloadedOnceThenServedFromMemory() async {
        let transport = StubTransport(Self.radarHandler())
        let loader = RainViewerTileLoader(transport: transport, clock: clock)
        let tile = RadarTilePath(z: 7, x: 64, y: 46)
        let first = await loader.tile(tile, frame: frame(), host: RainViewer.defaultHost)
        let second = await loader.tile(tile, frame: frame(), host: RainViewer.defaultHost)
        #expect(first == Data("png".utf8))
        #expect(second == first)
        #expect(transport.callCount == 1)
        #expect(transport.requests.first?.url?.absoluteString
            == "https://tilecache.rainviewer.com/v2/radar/aa357df6ac7b/512/7/64/46/2/1_1.png")
    }

    @Test func simultaneousRequestsForOneTileShareTheDownload() async {
        let transport = StubTransport(Self.radarHandler())
        let loader = RainViewerTileLoader(transport: transport, clock: clock)
        let tile = RadarTilePath(z: 6, x: 32, y: 23)
        async let first = loader.tile(tile, frame: frame(), host: RainViewer.defaultHost)
        async let second = loader.tile(tile, frame: frame(), host: RainViewer.defaultHost)
        let results = await [first, second]
        #expect(results.allSatisfy { $0 == Data("png".utf8) })
        #expect(transport.callCount == 1)
    }

    @Test func deeperZoomsOnlyEverAskTheZoomSevenParent() async {
        let transport = StubTransport(Self.radarHandler())
        let loader = RainViewerTileLoader(transport: transport, clock: clock)
        // Corps factice : le découpage échoue, mais la requête partie est celle qui compte.
        let deep = await loader.tile(RadarTilePath(z: 9, x: 259, y: 187), frame: frame(), host: RainViewer.defaultHost)
        _ = await loader.tile(RadarTilePath(z: 9, x: 258, y: 186), frame: frame(), host: RainViewer.defaultHost)
        #expect(deep == nil)
        #expect(transport.callCount == 1)
        #expect(transport.requests.first?.url?.absoluteString.contains("/512/7/64/46/") == true)
        #expect(transport.requests.allSatisfy { !($0.url?.absoluteString.contains("/512/9/") ?? true) })
    }

    @Test func failedTileIsNotAskedAgainForAMinute() async {
        let transport = StubTransport(Self.radarHandler(status: 500))
        let loader = RainViewerTileLoader(transport: transport, clock: clock)
        let tile = RadarTilePath(z: 7, x: 64, y: 46)
        #expect(await loader.tile(tile, frame: frame(), host: RainViewer.defaultHost) == nil)
        #expect(await loader.tile(tile, frame: frame(), host: RainViewer.defaultHost) == nil)
        #expect(transport.callCount == 1)
        clock.advance(by: RainViewerTileLoader.failureMemory)
        transport.respond(Self.radarHandler())
        #expect(await loader.tile(tile, frame: frame(), host: RainViewer.defaultHost) == Data("png".utf8))
        #expect(transport.callCount == 2)
    }

    @Test func tilesBeyondTheBudgetStayEmptyAndAreReported() async {
        let transport = StubTransport(Self.radarHandler())
        let reports = DateRecorder()
        let loader = RainViewerTileLoader(transport: transport, clock: clock) { reports.append($0) }
        for index in 0..<RadarRequestBudget.limit {
            _ = await loader.tile(RadarTilePath(z: 7, x: index, y: 0), frame: frame(), host: RainViewer.defaultHost)
        }
        #expect(transport.callCount == RadarRequestBudget.limit)
        #expect(await loader.tile(RadarTilePath(z: 7, x: 100, y: 0), frame: frame(), host: RainViewer.defaultHost) == nil)
        #expect(await loader.tile(RadarTilePath(z: 7, x: 101, y: 0), frame: frame(), host: RainViewer.defaultHost) == nil)
        #expect(transport.callCount == RadarRequestBudget.limit)
        #expect(reports.dates == [F.now])

        clock.advance(by: RadarRequestBudget.window)
        #expect(await loader.tile(RadarTilePath(z: 7, x: 100, y: 0), frame: frame(), host: RainViewer.defaultHost)
            == Data("png".utf8))
        #expect(transport.callCount == RadarRequestBudget.limit + 1)
    }

    @Test func failuresAreReportedAtMostEveryThirtySeconds() async {
        let transport = StubTransport(Self.radarHandler(status: 500))
        let reports = DateRecorder()
        let loader = RainViewerTileLoader(transport: transport, clock: clock) { reports.append($0) }
        _ = await loader.tile(RadarTilePath(z: 7, x: 1, y: 0), frame: frame(), host: RainViewer.defaultHost)
        clock.advance(by: 10)
        _ = await loader.tile(RadarTilePath(z: 7, x: 2, y: 0), frame: frame(), host: RainViewer.defaultHost)
        clock.advance(by: RainViewerTileLoader.reportInterval)
        _ = await loader.tile(RadarTilePath(z: 7, x: 3, y: 0), frame: frame(), host: RainViewer.defaultHost)
        #expect(reports.dates == [F.now, F.now.addingTimeInterval(10 + RainViewerTileLoader.reportInterval)])
    }

    @Test func radarServiceShowsRecentTileFailures() async {
        let transport = StubTransport(Self.radarHandler(status: 500))
        let service = LiveRadarService(transport: transport, clock: clock)
        #expect(service.lastTileFailure == nil)
        _ = await service.tiles.tile(RadarTilePath(z: 7, x: 64, y: 46), frame: frame(), host: RainViewer.defaultHost)
        for _ in 0..<20 where service.lastTileFailure == nil { await Task.yield() }
        #expect(service.lastTileFailure == F.now)
    }

    @Test func croppedTilesAreServedFromTheirOwnCache() async throws {
        let parent = try #require(RadarImage.render(size: 512) { context in
            context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
        })
        let crop = RadarTiles.source(for: RadarTilePath(z: 9, x: 259, y: 187)).crop
        let expected = try #require(RadarImage.crop(parent, crop: crop, size: RainViewer.tileSize))
        let transport = DataTransport(parent)
        // Juste la place de la découpe : la tuile parente est évincée dès que la découpe est rangée.
        let loader = RainViewerTileLoader(transport: transport, clock: clock, byteLimit: expected.count)
        let first = await loader.tile(RadarTilePath(z: 9, x: 259, y: 187), frame: frame(), host: RainViewer.defaultHost)
        let second = await loader.tile(RadarTilePath(z: 9, x: 259, y: 187), frame: frame(), host: RainViewer.defaultHost)
        #expect(first == expected)
        #expect(second == expected)
        #expect(transport.callCount == 1)
        #expect(await loader.cachedBytes == expected.count)
    }

    @Test func cacheIsBoundedInBytes() async {
        let transport = StubTransport(Self.radarHandler())
        let loader = RainViewerTileLoader(transport: transport, clock: clock, byteLimit: 10)
        for index in 0..<4 {
            _ = await loader.tile(RadarTilePath(z: 7, x: index, y: 0), frame: frame(), host: RainViewer.defaultHost)
        }
        #expect(await loader.cachedBytes == 9)
        _ = await loader.tile(RadarTilePath(z: 7, x: 3, y: 0), frame: frame(), host: RainViewer.defaultHost)
        #expect(transport.callCount == 4)
        _ = await loader.tile(RadarTilePath(z: 7, x: 0, y: 0), frame: frame(), host: RainViewer.defaultHost)
        #expect(transport.callCount == 5)
    }

    @Test func inactivePageSendsNoTileAndEmptiesTheCache() async {
        let transport = StubTransport(Self.radarHandler())
        let loader = RainViewerTileLoader(transport: transport, clock: clock)
        let tile = RadarTilePath(z: 7, x: 64, y: 46)
        _ = await loader.tile(tile, frame: frame(), host: RainViewer.defaultHost)
        #expect(await loader.cachedBytes == 3)
        await loader.setActive(false)
        #expect(await loader.cachedBytes == 0)
        #expect(await loader.tile(tile, frame: frame(), host: RainViewer.defaultHost) == nil)
        #expect(await loader.tile(RadarTilePath(z: 9, x: 259, y: 187), frame: frame(), host: RainViewer.defaultHost) == nil)
        #expect(transport.callCount == 1)
        await loader.setActive(true)
        #expect(await loader.tile(tile, frame: frame(), host: RainViewer.defaultHost) == Data("png".utf8))
        #expect(transport.callCount == 2)
    }

    @Test func memoryWarningEmptiesTheCache() async {
        let transport = StubTransport(Self.radarHandler())
        let loader = RainViewerTileLoader(transport: transport, clock: clock)
        let tile = RadarTilePath(z: 7, x: 64, y: 46)
        _ = await loader.tile(tile, frame: frame(), host: RainViewer.defaultHost)
        await loader.purge()
        #expect(await loader.cachedBytes == 0)
        _ = await loader.tile(tile, frame: frame(), host: RainViewer.defaultHost)
        #expect(transport.callCount == 2)
    }

    // MARK: Destinations

    func makeDestinations(_ transport: StubTransport) -> LiveDestinationWeatherService {
        LiveDestinationWeatherService(transport: transport, clock: clock, time: .paris, store: store)
    }

    @Test func destinationsAreFetchedInOneCallAndKeptOnDisk() async {
        let transport = StubTransport(Self.openMeteoHandler())
        let service = makeDestinations(transport)
        await service.refresh(places: [F.limoges, F.bordeaux], isVisible: true, force: false)
        #expect(transport.callCount == 1)
        #expect(service.forecasts?.places.map(\.place.name) == ["Limoges", "Bordeaux"])
        #expect(service.forecasts?.fetchedAt == F.now)
        #expect(service.status == .loaded)
        #expect(service.health == .ok)

        let reopened = makeDestinations(StubTransport(Self.openMeteoHandler()))
        #expect(reopened.forecasts == service.forecasts)
        #expect(reopened.health == .ok)
    }

    @Test func destinationsAreNeverFetchedWhileHiddenOrWithoutPlaces() async {
        let transport = StubTransport(Self.openMeteoHandler())
        let service = makeDestinations(transport)
        await service.refresh(places: [F.limoges], isVisible: false, force: true)
        await service.refresh(places: [], isVisible: true, force: true)
        #expect(transport.callCount == 0)
        #expect(service.forecasts == nil)
    }

    @Test func changingThePlacesBypassesTheCache() async {
        let transport = StubTransport(Self.openMeteoHandler())
        let service = makeDestinations(transport)
        await service.refresh(places: [F.limoges, F.bordeaux], isVisible: true, force: false)
        clock.advance(by: 60)
        await service.refresh(places: [F.limoges, F.bordeaux], isVisible: true, force: false)
        #expect(transport.callCount == 1)
        await service.refresh(places: [F.limoges], isVisible: true, force: false)
        #expect(transport.callCount == 2)
        #expect(service.forecasts?.places.count == 1)
        #expect(service.forecasts?.places.first?.days.count == 3)
    }

    @Test func placesChangedDuringACallGetTheirOwnCallAfterIt() async {
        let transport = HeldTransport(Self.openMeteoHandler())
        let service = LiveDestinationWeatherService(transport: transport, clock: clock, time: .paris, store: store)
        let first = Task { await service.refresh(places: [F.limoges, F.bordeaux], isVisible: true, force: false) }
        for _ in 0..<100 where transport.callCount == 0 { await Task.yield() }
        #expect(transport.callCount == 1)
        let sameAgain = Task { await service.refresh(places: [F.limoges, F.bordeaux], isVisible: true, force: true) }
        let changed = Task { await service.refresh(places: [F.limoges], isVisible: true, force: false) }
        for _ in 0..<20 { await Task.yield() }
        #expect(transport.callCount == 1)
        transport.release()
        await first.value
        await sameAgain.value
        await changed.value
        #expect(transport.callCount == 2)
        #expect(service.forecasts?.places.map { $0.place } == [F.limoges])
    }

    @Test func destinationFailureKeepsTheLastForecasts() async {
        let transport = StubTransport(Self.openMeteoHandler())
        let service = makeDestinations(transport)
        await service.refresh(places: [F.limoges], isVisible: true, force: false)
        transport.respond { _ in throw HTTPError.offline }
        clock.advance(by: DestinationRefreshPolicy.ttl)
        await service.refresh(places: [F.limoges], isVisible: true, force: false)
        #expect(transport.callCount == 2)
        #expect(service.forecasts?.fetchedAt == F.now)
        #expect(service.status == .stale(HTTPError.offline.localizedDescription))
        #expect(service.health == .degraded("Destinations hors ligne."))
        #expect(service.retryAt == clock.now.addingTimeInterval(DestinationRefreshPolicy.failureBackoff))
    }

    @Test func destinationFailureWithoutCacheIsUnavailable() async {
        let transport = StubTransport(Self.openMeteoHandler(status: 400))
        let service = makeDestinations(transport)
        await service.refresh(places: [F.limoges], isVisible: true, force: false)
        let message = HTTPError.status(400, nil).localizedDescription
        #expect(service.status == .failed(message))
        #expect(service.health == .unavailable(message))
    }

    @Test func citySearchUsesGeocoding() async throws {
        let transport = StubTransport(Self.openMeteoHandler())
        let service = makeDestinations(transport)
        #expect(try await service.search("C").isEmpty)
        #expect(transport.callCount == 0)
        let places = try await service.search("Carcassonne")
        #expect(places.first?.detail == "Occitanie, France")
        #expect(transport.callCount == 1)

        transport.respond(Self.openMeteoHandler(status: 500))
        await #expect(throws: HTTPError.self) { try await service.search("Carcassonne") }
    }

    // MARK: Démo

    @Test func demoRadarHasThirteenRecentFramesAndDrawsTiles() async throws {
        let service = DemoRadarService(clock: clock, home: WeatherFixtures.toulouse)
        let catalog = try #require(service.catalog)
        #expect(catalog.past.count == 13)
        #expect(catalog.nowcast.isEmpty)
        let frames = RadarFrameSelection.frames(catalog, now: clock.now)
        #expect(frames.count == 6)
        #expect(!RadarFrameSelection.isStale(frames, now: clock.now))
        let tile = RadarTiles.tile(for: WeatherFixtures.toulouse, zoom: 8)
        let data = await service.tiles.tile(tile, frame: frames[0], host: catalog.host)
        #expect(data?.isEmpty == false)
    }

    @Test func demoDestinationsFollowThePolicyAndCoverThreeDays() async throws {
        let service = DemoDestinationWeatherService(clock: clock, time: .paris)
        await service.refresh(places: DemoDestinationWeatherService.samplePlaces, isVisible: false, force: true)
        #expect(service.forecasts == nil)
        await service.refresh(places: DemoDestinationWeatherService.samplePlaces, isVisible: true, force: false)
        let forecasts = try #require(service.forecasts)
        #expect(forecasts.places.count == 3)
        #expect(forecasts.places.allSatisfy { $0.days.count == OpenMeteoMulti.forecastDays })
        #expect(DestinationPlaces.visibleDays(forecasts.places[0].days, now: clock.now, time: .paris).count == 2)
        #expect(try await service.search("Bi").count == 2)
    }

    @Test func extrasFollowTheWeatherMode() {
        let environment = ServiceEnvironment(clock: clock, time: .paris, secrets: InMemorySecretStore([:]), store: store,
                                             http: StubTransport(Self.radarHandler()), defaultMode: .live)
        let settings = SettingsStore(store: store)
        let demo = WeatherExtrasFactory.make(mode: .demo, environment: environment, settings: settings)
        #expect(demo.radar.mode == .demo)
        #expect(demo.destinations.mode == .demo)
        let live = WeatherExtrasFactory.make(mode: .live, environment: environment, settings: settings)
        #expect(live.radar.mode == .live)
        #expect(live.destinations.mode == .live)
    }
}

/// Garde les dates remontées par le chargeur de tuiles.
final class DateRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Date] = []

    var dates: [Date] { lock.withLock { stored } }

    func append(_ date: Date) {
        lock.withLock { stored.append(date) }
    }
}

/// Répond toujours les mêmes octets, pour servir une vraie image.
final class DataTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let body: Data
    private var count = 0

    init(_ body: Data) {
        self.body = body
    }

    var callCount: Int { lock.withLock { count } }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { count += 1 }
        return (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

/// Retient les réponses jusqu'à `release()`, pour observer ce qui se passe pendant un appel.
final class HeldTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let stub: StubTransport
    private var released = false

    init(_ handler: @escaping StubTransport.Handler) {
        stub = StubTransport(handler)
    }

    var callCount: Int { stub.callCount }

    func release() {
        lock.withLock { released = true }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let response = try await stub.data(for: request)
        while !lock.withLock({ released }) {
            await Task.yield()
        }
        return response
    }
}
