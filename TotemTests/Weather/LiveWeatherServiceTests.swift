import Foundation
import Testing
@testable import Totem

@MainActor
struct LiveWeatherServiceTests {
    let clock = TestClock(WeatherFixtures.now)
    let store = InMemoryLocalStore()

    func makeService(_ transport: StubTransport, coordinates: @escaping @MainActor () -> Coordinates = { WeatherFixtures.toulouse })
        -> LiveWeatherService {
        LiveWeatherService(transport: transport, clock: clock, time: .paris, store: store, coordinates: coordinates)
    }

    @Test func firstRefreshFetchesForecastAndAirQuality() async {
        let transport = StubTransport(WeatherFixtures.handler())
        let service = makeService(transport)
        await service.refresh(force: false)
        #expect(transport.callCount == 2)
        #expect(service.snapshot?.current.temperatureC == 9.3)
        #expect(service.snapshot?.hourly.count == 12)
        #expect(service.snapshot?.fetchedAt == WeatherFixtures.now)
        #expect(service.airQuality?.europeanAqi == 32)
        #expect(service.airQuality?.level?.label == "Moyen")
        #expect(service.status == .loaded)
        #expect(service.health == .ok)
    }

    @Test func cacheIsServedUntilItExpires() async {
        let transport = StubTransport(WeatherFixtures.handler())
        let service = makeService(transport)
        await service.refresh(force: false)
        #expect(transport.callCount == 2)
        clock.advance(by: LiveWeatherService.forecastTTL - 1)
        await service.refresh(force: false)
        #expect(transport.callCount == 2)
        clock.advance(by: 2)
        await service.refresh(force: false)
        #expect(transport.callCount == 4)
        #expect(service.snapshot?.fetchedAt == clock.now)
    }

    @Test func forceBypassesTheCache() async {
        let transport = StubTransport(WeatherFixtures.handler())
        let service = makeService(transport)
        await service.refresh(force: false)
        await service.refresh(force: true)
        #expect(transport.callCount == 4)
    }

    @Test func tooManyRequestsServesTheLastDataAndWaitsSixtySeconds() async {
        let transport = StubTransport(WeatherFixtures.handler())
        let service = makeService(transport)
        await service.refresh(force: false)
        let first = service.snapshot
        clock.advance(by: LiveWeatherService.forecastTTL + 1)
        transport.respond(WeatherFixtures.handler(status: 429))
        await service.refresh(force: false)
        #expect(transport.callCount == 4)
        #expect(service.snapshot?.fetchedAt == WeatherFixtures.now)
        #expect(service.snapshot?.current == first?.current)
        #expect(service.status == .stale(HTTPError.status(429, nil).localizedDescription))
        #expect(service.health == .degraded("Hors ligne, données de 14:20."))

        clock.advance(by: 30)
        await service.refresh(force: true)
        #expect(transport.callCount == 4)

        clock.advance(by: 31)
        transport.respond(WeatherFixtures.handler())
        await service.refresh(force: false)
        #expect(transport.callCount == 6)
        #expect(service.snapshot?.fetchedAt == clock.now)
        #expect(service.status == .loaded)
    }

    @Test func retryDuringTheWaitIsScheduledAtItsEnd() async {
        let transport = StubTransport { _ in throw HTTPError.offline }
        let service = makeService(transport)
        await service.refresh(force: false)
        #expect(transport.callCount == 2)
        #expect(service.retryAt == WeatherFixtures.now.addingTimeInterval(LiveWeatherService.failureBackoff))

        clock.advance(by: 20)
        await service.refresh(force: true)
        #expect(transport.callCount == 2)
        #expect(WeatherFreshness.retryText(retryAt: service.retryAt, now: clock.now) == "Nouvel essai dans 40 s")

        transport.respond(WeatherFixtures.handler())
        clock.advance(by: 40)
        for _ in 0..<1000 where service.status != .loaded {
            await Task.yield()
        }
        #expect(transport.callCount == 4)
        #expect(service.status == .loaded)
        #expect(service.retryAt == nil)
    }

    @Test func networkErrorWithoutCacheIsUnavailable() async {
        let transport = StubTransport { _ in throw HTTPError.offline }
        let service = makeService(transport)
        await service.refresh(force: false)
        #expect(service.snapshot == nil)
        #expect(service.status == .failed(HTTPError.offline.localizedDescription))
        #expect(service.health == .unavailable(HTTPError.offline.localizedDescription))
    }

    @Test func airQualityFailureAloneStillServesTheForecast() async {
        let transport = StubTransport(WeatherFixtures.handler(airStatus: 500))
        let service = makeService(transport)
        await service.refresh(force: false)
        #expect(service.airQuality == nil)
        #expect(service.snapshot.map { WeatherCode.label($0.current.weatherCode) } == "Nuageux")
        #expect(service.status == .loaded)
    }

    @Test func airQualityThatCannotBeRenewedDisappearsAfterThirtyMinutes() async {
        let transport = StubTransport(WeatherFixtures.handler())
        let service = makeService(transport)
        await service.refresh(force: false)
        #expect(service.airQuality?.europeanAqi == 32)

        transport.respond(WeatherFixtures.handler(airStatus: 500))
        clock.advance(by: LiveWeatherService.forecastTTL + 1)
        await service.refresh(force: false)
        #expect(service.airQuality?.europeanAqi == 32)

        clock.advance(by: LiveWeatherService.airQualityMaxAge - LiveWeatherService.forecastTTL)
        await service.refresh(force: false)
        #expect(service.airQuality == nil)
        #expect(service.snapshot != nil)

        transport.respond(WeatherFixtures.handler())
        clock.advance(by: LiveWeatherService.forecastTTL + 1)
        await service.refresh(force: false)
        #expect(service.airQuality?.europeanAqi == 32)
    }

    @Test func simultaneousRequestsShareOneFetch() async {
        let transport = StubTransport(WeatherFixtures.handler())
        let service = makeService(transport)
        async let first: Void = service.refresh(force: false)
        async let second: Void = service.refresh(force: false)
        async let third: Void = service.refresh(force: true)
        _ = await (first, second, third)
        #expect(transport.callCount == 2)
    }

    @Test func lastDataIsShownOfflineAfterARestart() async {
        let online = StubTransport(WeatherFixtures.handler())
        await makeService(online).refresh(force: false)

        clock.advance(by: 3600)
        let offline = StubTransport { _ in throw HTTPError.offline }
        let restarted = makeService(offline)
        #expect(restarted.snapshot?.fetchedAt == WeatherFixtures.now)
        #expect(restarted.snapshot?.hourly.first.map { TimeContext.paris.iso8601($0.time) } == "2026-12-07T15:00:00+01:00")
        #expect(restarted.airQuality == nil, "une qualité de l'air d'une heure n'est plus affichée")
        await restarted.refresh(force: false)
        #expect(offline.callCount == 2)
        #expect(restarted.snapshot?.fetchedAt == WeatherFixtures.now)
        #expect(restarted.status == .stale(HTTPError.offline.localizedDescription))
    }

    @Test func cacheOfAnotherPlaceIsIgnored() async {
        let online = StubTransport(WeatherFixtures.handler())
        await makeService(online).refresh(force: false)
        let elsewhere = makeService(StubTransport { _ in throw HTTPError.offline }) {
            Coordinates(latitude: 45.83, longitude: 1.26)
        }
        #expect(elsewhere.snapshot == nil)
    }

    @Test func changingTheCoordinatesRefetches() async {
        let place = Place()
        let transport = StubTransport(WeatherFixtures.handler())
        let service = makeService(transport) { place.coordinates }
        await service.refresh(force: false)
        place.coordinates = Coordinates(latitude: 45.83, longitude: 1.26)
        await service.refresh(force: false)
        #expect(transport.callCount == 4)
        #expect(transport.requests.last?.url?.absoluteString.contains("latitude=45.83") == true)
    }

    @Test func newPlaceNeverShowsTheOldPlaceAfterAFailure() async {
        let place = Place()
        let transport = StubTransport(WeatherFixtures.handler())
        let service = makeService(transport) { place.coordinates }
        await service.refresh(force: false)
        #expect(service.snapshot != nil)

        place.coordinates = Coordinates(latitude: 45.83, longitude: 1.26)
        transport.respond { _ in throw HTTPError.offline }
        await service.refresh(force: true)
        #expect(service.snapshot == nil)
        #expect(service.airQuality == nil)
        #expect(service.nowcast == nil)
        #expect(service.status == .failed(HTTPError.offline.localizedDescription))

        let restarted = makeService(StubTransport { _ in throw HTTPError.offline }) { place.coordinates }
        #expect(restarted.snapshot == nil)
    }

    @Test func rainInTheHourRefreshesEveryFiveMinutes() async {
        let transport = StubTransport(WeatherFixtures.handler())
        let service = makeService(transport)
        await service.refresh(force: false)
        await service.refreshNowcast()
        #expect(transport.callCount == 2)
        #expect(RainOutlook.evaluate(service.nowcast, now: clock.now) == nil)

        clock.advance(by: LiveWeatherService.nowcastTTL + 1)
        await service.refreshNowcast()
        #expect(transport.callCount == 3)
        #expect(transport.requests.last?.url?.absoluteString.contains("hourly=") == false)
        #expect(service.nowcast?.fetchedAt == clock.now)
        // 13:25:01Z, pluie à partir de 13:45Z.
        #expect(RainOutlook.evaluate(service.nowcast, now: clock.now) == .startsAt(iso("2026-12-07T13:45:00Z")))
    }

    @Test func forecastCarriesTheRainQuarters() async {
        let transport = StubTransport { request in
            let url = request.url!.absoluteString
            if url.contains("air-quality") { return (200, WeatherFixtures.airQuality) }
            // Pluie de 13:30Z à 13:45Z : en cours à 13:35Z.
            return (200, WeatherFixtures.forecast(rain: [(15, 0.8)]))
        }
        let service = makeService(transport)
        await service.refresh(force: false)
        #expect(RainOutlook.evaluate(service.nowcast, now: clock.now) == .startsAt(iso("2026-12-07T13:30:00Z")))
        clock.advance(by: 15 * 60)
        #expect(RainOutlook.evaluate(service.nowcast, now: clock.now) == .ongoing)
    }

    @Test func startReturnsQuicklyAndStopEndsTheLoop() async {
        let transport = StubTransport(WeatherFixtures.handler())
        let service = makeService(transport)
        await service.start()
        for _ in 0..<2000 where service.snapshot == nil {
            await Task.yield()
        }
        #expect(service.snapshot != nil)
        service.stop()
    }
}

@MainActor
private final class Place {
    var coordinates = WeatherFixtures.toulouse
}

@MainActor
struct DemoWeatherServiceTests {
    @Test func demoMatchesTheReferenceWithoutNetwork() {
        let service = DemoWeatherService(clock: TestClock(WeatherFixtures.now), time: .paris)
        let snapshot = service.snapshot
        #expect(snapshot?.hourly.count == 12)
        #expect(snapshot.map { TimeContext.paris.iso8601($0.hourly[0].time) } == "2026-12-07T14:00:00+01:00")
        #expect(snapshot?.daily.count == 7)
        #expect(snapshot.map { TimeContext.paris.iso8601($0.daily[4].date) } == "2026-12-11T00:00:00+01:00")
        #expect(snapshot?.current.weatherCode == 2)
        #expect(service.airQuality?.level == .fair)
        #expect(service.airQuality?.notablePollens.isEmpty == false)
        // Quarts d'heure calés comme ceux d'Open-Meteo : il est 13:20, la pluie commence au quart de 13:45.
        #expect(RainOutlook.evaluate(service.nowcast, now: WeatherFixtures.now) == .startsAt(iso("2026-12-07T13:45:00Z")))
        #expect(service.nowcast?.slots.allSatisfy { $0.start.timeIntervalSince1970.truncatingRemainder(dividingBy: 900) == 0 }
                == true)
        #expect(snapshot?.daily.allSatisfy { $0.sunrise != nil && $0.sunset != nil } == true)
    }
}
