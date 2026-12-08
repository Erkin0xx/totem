import Foundation
import Testing
@testable import Totem

/// Vérifications scriptées par adresse : le dernier résultat fourni est rejoué.
final class ScriptedProbe: SiteProbing, @unchecked Sendable {
    private let lock = NSLock()
    private var results: [URL: SiteProbeResult] = [:]
    private var recorded: [URL] = []

    var calls: [URL] { lock.withLock { recorded } }

    func set(_ url: URL, _ result: SiteProbeResult) {
        lock.withLock { results[url] = result }
    }

    func probe(_ url: URL, timeout: TimeInterval) async -> SiteProbeResult {
        lock.withLock {
            recorded.append(url)
            return results[url] ?? SiteProbeResult(statusCode: 200, responseTime: 0.1)
        }
    }
}

@MainActor
final class TestSiteHost: SiteMonitorHost {
    let demoHue: DemoHueService
    let demoNotifier = DemoNotifierService()
    let settings: SettingsStore
    var isGoodNight = false
    var isAbsent = false

    var hue: any HueService { demoHue }
    var notifier: any NotifierService { demoNotifier }
    var titles: [String] { demoNotifier.recentMessages.map(\.title).reversed() }

    init(settings: SettingsStore) {
        self.settings = settings
        demoHue = DemoHueService(settings: settings)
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

    private func make(sites: [MonitoredSite] = [testSite], light: String? = "demo-buffet",
                      http: StubTransport = rdap()) -> (LiveSiteMonitorService, TestSiteHost) {
        let settings = SettingsStore(store: store)
        settings.value.work.sites = sites
        settings.value.work.alertLightId = light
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

    @Test func downThenBackWithNotificationsAndRedLamp() async throws {
        let (service, host) = make()
        attach(service, host)
        let before = try #require(host.demoHue.light("demo-buffet"))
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
        let red = try #require(host.demoHue.light("demo-buffet"))
        #expect(red.isOn && red.brightness == 100 && red.colorHex != before.colorHex)
        #expect(service.memory.alertLamp?.states.first?.brightness == before.brightness)

        // Toujours en panne : ni nouvelle alerte, ni nouvel instantané de la lampe déjà rouge.
        advance(minutes: 15)
        await service.run(force: false)
        #expect(host.titles.count == 1)
        #expect(service.memory.alertLamp?.states.first?.colorHex == before.colorHex)

        probe.set(testSite.url, SiteProbeResult(statusCode: 200, responseTime: 0.2))
        advance(minutes: 15)
        await service.run(force: false)
        #expect(host.titles == ["Site tombé : client.fr", "Site rétabli : client.fr"])
        let restored = try #require(host.demoHue.light("demo-buffet"))
        #expect(restored.isOn == before.isOn)
        #expect(restored.brightness == before.brightness)
        #expect(restored.colorHex == before.colorHex)
        #expect(service.memory.alertLamp == nil)
    }

    @Test func chargerPlugIsNeverUsedAsAlertLamp() async {
        let (service, host) = make(light: DemoHueService.defaultChargerPlugId)
        attach(service, host)
        probe.set(testSite.url, SiteProbeResult(failure: .timeout))
        await service.run(force: true)
        await service.run(force: true)
        #expect(host.titles == ["Site tombé : client.fr"])
        #expect(service.memory.alertLamp == nil)
        #expect(host.demoHue.light(DemoHueService.defaultChargerPlugId)?.colorHex == nil)
    }

    @Test func lampSwitchedOffMeanwhileStaysOff() async throws {
        let (service, host) = make()
        attach(service, host)
        probe.set(testSite.url, SiteProbeResult(failure: .timeout))
        await service.run(force: true)
        await service.run(force: true)
        #expect(service.memory.alertLamp != nil)
        try await host.demoHue.allOff()
        probe.set(testSite.url, SiteProbeResult(statusCode: 200))
        await service.run(force: true)
        #expect(host.demoHue.light("demo-buffet")?.isOn == false)
        #expect(service.memory.alertLamp == nil)
    }

    @Test func noLampDuringAbsenceButRedOnReturn() async {
        let (service, host) = make()
        attach(service, host)
        host.isAbsent = true
        probe.set(testSite.url, SiteProbeResult(failure: .timeout))
        await service.run(force: true)
        await service.run(force: true)
        #expect(host.titles == ["Site tombé : client.fr"])
        #expect(service.memory.alertLamp == nil)
        host.isAbsent = false
        advance(minutes: 1)
        await service.run(force: false)
        #expect(service.memory.alertLamp != nil)
        #expect(host.titles.count == 1)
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

    @Test func localOutageIsNotCountedAgainstTheSites() async {
        let (service, host) = make(sites: [testSite, second])
        attach(service, host)
        probe.set(testSite.url, SiteProbeResult(failure: .timeout))
        probe.set(second.url, SiteProbeResult(failure: .unreachable))
        await service.run(force: true)
        await service.run(force: true)
        #expect(host.titles.isEmpty)
        #expect(service.statuses.allSatisfy { $0.light != .down })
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
        #expect(restarted.memory.alertLamp != nil)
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
