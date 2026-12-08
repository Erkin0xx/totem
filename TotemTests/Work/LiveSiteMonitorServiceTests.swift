import Foundation
import os
import Testing
@testable import Totem

/// Vérifications scriptées par adresse : le dernier résultat fourni est rejoué.
final class ScriptedProbe: SiteProbing, @unchecked Sendable {
    private let lock = NSLock()
    private var results: [URL: SiteProbeResult] = [:]
    private var recorded: [URL] = []

    var calls: [URL] { lock.withLock { recorded } }
    /// Attente avant de répondre, pour annuler un tour en cours.
    nonisolated(unsafe) var delay: Duration?

    func set(_ url: URL, _ result: SiteProbeResult) {
        lock.withLock { results[url] = result }
    }

    func probe(_ url: URL, timeout: TimeInterval) async -> SiteProbeResult {
        if let delay { try? await Task.sleep(for: delay) }
        return lock.withLock {
            recorded.append(url)
            return results[url] ?? SiteProbeResult(statusCode: 200, responseTime: 0.1)
        }
    }
}

@MainActor
final class TestSiteHost: SiteMonitorHost {
    let demoNotifier = DemoNotifierService()
    let settings: SettingsStore
    var isGoodNight = false

    var notifier: any NotifierService { demoNotifier }
    var titles: [String] { demoNotifier.recentMessages.map(\.title).reversed() }

    init(settings: SettingsStore) {
        self.settings = settings
    }
}

@MainActor
struct LiveSiteMonitorServiceTests {
    let clock = TestClock(iso("2026-12-08T09:40:00+01:00"))
    let store = InMemoryLocalStore()
    let probe = ScriptedProbe()
    let second = MonitoredSite(id: UUID(uuidString: "00000000-0000-4000-8000-0000000000B2")!,
                               url: URL(string: "https://atelier.fr/")!)

    private static func rdap(expiry: String = "2028-09-14T04:00:00Z") -> StubTransport {
        StubTransport { _ in
            (200, #"{"objectClassName":"domain","events":[{"eventAction":"expiration","eventDate":"\#(expiry)"}]}"#)
        }
    }

    private func make(sites: [MonitoredSite] = [testSite],
                      http: StubTransport = rdap()) -> (LiveSiteMonitorService, TestSiteHost) {
        let settings = SettingsStore(store: store)
        settings.value.work.sites = sites
        let service = LiveSiteMonitorService(prober: probe, http: http, clock: clock, time: .paris, store: store,
                                             settings: settings)
        let host = TestSiteHost(settings: settings)
        return (service, host)
    }

    private func attach(_ service: LiveSiteMonitorService, _ host: TestSiteHost) {
        service.start(host: host)
        service.stop()
    }

    private func advance(minutes: Double) { clock.advance(by: minutes * 60) }

    @Test func downThenBackWithNotificationsOnly() async {
        let (service, host) = make()
        attach(service, host)
        probe.set(testSite.url, SiteProbeResult(statusCode: 503, responseTime: 0.8, failure: .http(503)))

        await service.run(force: false)
        #expect(host.titles.isEmpty)
        #expect(service.statuses.first?.light == .suspect)

        advance(minutes: 1)
        await service.run(force: false)
        #expect(probe.calls.count == 1)

        advance(minutes: 1)
        await service.run(force: false)
        #expect(host.titles == ["Site tombé : client.fr"])
        #expect(service.statuses.first?.light == .down)
        // Une erreur HTTP ne fait jamais sonder la référence.
        #expect(!probe.calls.contains(SitePolicy.referenceURL))

        advance(minutes: 15)
        await service.run(force: false)
        #expect(host.titles.count == 1)

        probe.set(testSite.url, SiteProbeResult(statusCode: 200, responseTime: 0.2))
        advance(minutes: 15)
        await service.run(force: false)
        #expect(host.titles == ["Site tombé : client.fr", "Site rétabli : client.fr"])
    }

    @Test func nothingDuringGoodNight() async {
        let (service, host) = make()
        attach(service, host)
        host.isGoodNight = true
        await service.run(force: true)
        #expect(probe.calls.isEmpty)
    }

    @Test func checksFollowTheCadence() async {
        let (service, host) = make()
        attach(service, host)
        await service.run(force: false)
        advance(minutes: 10)
        await service.run(force: false)
        #expect(probe.calls.count == 1)
        advance(minutes: 5)
        await service.run(force: false)
        #expect(probe.calls.count == 2)
    }

    @Test func rdapAtMostOnceADayPerDomain() async {
        let http = Self.rdap()
        let (service, host) = make(sites: [testSite, MonitoredSite(url: URL(string: "https://blog.client.fr/")!)], http: http)
        attach(service, host)
        await service.run(force: true)
        await service.run(force: true)
        #expect(http.callCount == 1)
        #expect(http.requests.first?.url?.absoluteString == "https://rdap.org/domain/client.fr")
        #expect(service.statuses.first?.domainExpiry == iso("2028-09-14T04:00:00Z"))
        advance(minutes: 24 * 60)
        await service.run(force: false)
        #expect(http.callCount == 2)
    }

    @Test func expiryAlertsOncePerDay() async {
        let http = Self.rdap(expiry: "2026-12-18T10:00:00Z")
        let (service, host) = make(http: http)
        attach(service, host)
        probe.set(testSite.url, SiteProbeResult(statusCode: 200, responseTime: 0.1,
                                                certificateExpiry: iso("2026-12-13T00:00:00Z")))
        await service.run(force: true)
        #expect(Set(host.titles) == ["Certificat à renouveler : client.fr", "Domaine à renouveler : client.fr"])
        advance(minutes: 60)
        await service.run(force: true)
        #expect(host.titles.count == 2)
        advance(minutes: 24 * 60)
        await service.run(force: true)
        #expect(host.titles.count == 4)
    }

    @Test func nginxDownOnTwoSitesIsCounted() async {
        let (service, host) = make(sites: [testSite, second])
        attach(service, host)
        probe.set(testSite.url, SiteProbeResult(failure: .unreachable))
        probe.set(second.url, SiteProbeResult(failure: .unreachable))
        await service.run(force: true)
        await service.run(force: true)
        // Les deux sites refusent la connexion, mais la référence répond : ce sont bien les sites.
        #expect(host.titles == ["Site tombé : client.fr", "Site tombé : atelier.fr"])
        #expect(probe.calls.filter { $0 == SitePolicy.referenceURL }.count == 2)
    }

    @Test func boxWithoutInternetIsNotCounted() async {
        let (service, host) = make(sites: [testSite, second])
        attach(service, host)
        probe.set(testSite.url, SiteProbeResult(failure: .timeout))
        probe.set(second.url, SiteProbeResult(failure: .unreachable))
        probe.set(SitePolicy.referenceURL, SiteProbeResult(failure: .timeout))
        await service.run(force: true)
        await service.run(force: true)
        await service.run(force: true)
        #expect(host.titles.isEmpty)
        #expect(service.statuses.allSatisfy { $0.light != .down })
    }

    @Test func singleSiteTimeoutIsCountedWhenTheReferenceAnswers() async {
        let (service, host) = make()
        attach(service, host)
        probe.set(testSite.url, SiteProbeResult(failure: .timeout))
        await service.run(force: true)
        await service.run(force: true)
        #expect(host.titles == ["Site tombé : client.fr"])
        probe.set(SitePolicy.referenceURL, SiteProbeResult(failure: .unreachable))
        probe.set(testSite.url, SiteProbeResult(statusCode: 200))
        await service.run(force: true)
        #expect(host.titles.last == "Site rétabli : client.fr")
    }

    @Test func stopCancelsTheRunningCheck() async {
        let (service, host) = make()
        attach(service, host)
        probe.set(testSite.url, SiteProbeResult(failure: .timeout))
        await service.run(force: true)
        probe.delay = .milliseconds(200)
        async let second: Void = service.run(force: true)
        try? await Task.sleep(for: .milliseconds(50))
        service.stop()
        await second
        #expect(host.titles.isEmpty)
        #expect(service.memory.sites[testSite.id.uuidString]?.consecutiveFailures == 1)
        #expect(!service.isChecking)
    }

    @Test func unchangedStatusesAreNotReassigned() async {
        let (service, host) = make()
        attach(service, host)
        await service.run(force: true)
        let changed = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking { _ = service.statuses; _ = service.health } onChange: { changed.withLock { $0 = true } }
        service.reconfigure()
        advance(minutes: 1)
        await service.run(force: false)
        #expect(!changed.withLock { $0 })
    }

    @Test func memorySurvivesARestart() async {
        let (service, host) = make()
        attach(service, host)
        probe.set(testSite.url, SiteProbeResult(failure: .timeout))
        await service.run(force: true)
        await service.run(force: true)
        #expect(host.titles.count == 1)

        let (restarted, newHost) = make()
        attach(restarted, newHost)
        #expect(restarted.statuses.first?.light == .down)
        await restarted.run(force: true)
        #expect(newHost.titles.isEmpty)
    }

    @Test func removedSitesAreForgotten() async {
        let (service, host) = make(sites: [testSite, second])
        attach(service, host)
        await service.run(force: true)
        host.settings.value.work.sites = [second]
        service.reconfigure()
        #expect(service.statuses.map(\.site) == [second])
        #expect(service.memory.sites.keys.sorted() == [second.id.uuidString])
    }

    @Test func demoServiceShowsSitesWithoutNetwork() {
        let settings = SettingsStore(store: InMemoryLocalStore())
        let demo = DemoSiteMonitorService(clock: clock, settings: settings)
        #expect(demo.statuses.map(\.light) == [.up, .up, .down])
        settings.value.work.sites = [testSite]
        demo.reconfigure()
        #expect(demo.statuses.map(\.site) == [testSite])
    }
}
