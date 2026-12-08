import Foundation

/// Ce dont la surveillance a besoin pour alerter, lu à chaque usage : un service reconstruit (bascule
/// Réel et Démo) est pris en compte sans redémarrer la surveillance.
@MainActor
protocol SiteMonitorHost: AnyObject {
    var hue: any HueService { get }
    var notifier: any NotifierService { get }
    var settings: SettingsStore { get }
    var isGoodNight: Bool { get }
    var isAbsent: Bool { get }
}

@MainActor
final class ServicesSiteMonitorHost: SiteMonitorHost {
    private unowned let services: AppServices

    init(services: AppServices) {
        self.services = services
    }

    var hue: any HueService { services.hue }
    var notifier: any NotifierService { services.notifier }
    var settings: SettingsStore { services.settings }
    var isGoodNight: Bool { services.modes.isActive(.goodNight) }
    var isAbsent: Bool { services.supabase.presence.state == .absent }
}

/// État des sites : vérification HTTPS, certificats et domaines. Le service tourne seul tant que l'app
/// est au premier plan (une boucle à la minute qui décide de ce qui est dû), sauf pendant Bonne nuit.
@MainActor
protocol SiteMonitorService: TotemService {
    var statuses: [SiteStatus] { get }
    var isChecking: Bool { get }
    var lastRun: Date? { get }

    func start(host: any SiteMonitorHost)
    func stop()
    /// Bouton Vérifier : tous les sites tout de suite.
    func checkNow() async
    /// Relit la liste des sites sans appeler le réseau.
    func reconfigure()
}

/// Démo : des sites factices au voyant figé, sans réseau, sans alerte ni lampe.
@MainActor
@Observable
final class DemoSiteMonitorService: SiteMonitorService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var statuses: [SiteStatus] = []
    private(set) var isChecking = false
    private(set) var lastRun: Date?
    private let clock: any AppClock
    private let settings: SettingsStore

    static let demoSites = [
        MonitoredSite(id: UUID(uuidString: "6F1C2B0A-0000-4000-8000-000000000001")!,
                      url: URL(string: "https://atelier-lumen.fr/")!),
        MonitoredSite(id: UUID(uuidString: "6F1C2B0A-0000-4000-8000-000000000002")!,
                      url: URL(string: "https://www.boulangerie-dupont.fr/")!),
        MonitoredSite(id: UUID(uuidString: "6F1C2B0A-0000-4000-8000-000000000003")!,
                      url: URL(string: "https://studio-camille.com/")!),
    ]

    init(clock: any AppClock, settings: SettingsStore) {
        self.clock = clock
        self.settings = settings
        build()
    }

    func start(host: any SiteMonitorHost) { build() }
    func stop() {}
    func checkNow() async { build() }
    func reconfigure() { build() }

    private func build() {
        let now = clock.now
        let configured = settings.value.work.sites
        let sites = configured.isEmpty ? Self.demoSites : configured
        lastRun = now.addingTimeInterval(-4 * 60)
        statuses = sites.enumerated().map { index, site in
            Self.demoStatus(site, variant: configured.isEmpty ? index : 0, now: now)
        }
    }

    static func demoStatus(_ site: MonitoredSite, variant: Int, now: Date) -> SiteStatus {
        let day: TimeInterval = 86_400
        let checked = now.addingTimeInterval(-4 * 60)
        let domain = SiteRules.domain(of: site)
        switch variant {
        case 1:
            return SiteStatus(site: site, light: .up, lastCheck: checked, statusCode: 200, responseTime: 0.412,
                              certificateExpiry: now.addingTimeInterval(9 * day), domain: domain,
                              domainExpiry: now.addingTimeInterval(320 * day))
        case 2:
            return SiteStatus(site: site, light: .down, lastCheck: checked, statusCode: 503, responseTime: 0.95,
                              failure: .http(503), failingSince: now.addingTimeInterval(-26 * 60),
                              certificateExpiry: now.addingTimeInterval(71 * day), domain: domain,
                              domainExpiry: now.addingTimeInterval(11 * day))
        default:
            return SiteStatus(site: site, light: .up, lastCheck: checked, statusCode: 200, responseTime: 0.184,
                              certificateExpiry: now.addingTimeInterval(63 * day), domain: domain,
                              domainExpiry: now.addingTimeInterval(210 * day))
        }
    }
}

@MainActor
enum SiteMonitorServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any SiteMonitorService {
        switch mode {
        case .live:
            LiveSiteMonitorService(prober: URLSessionSiteProbe(), http: environment.http, clock: environment.clock,
                                   time: environment.time, store: environment.store, settings: settings)
        case .demo:
            DemoSiteMonitorService(clock: environment.clock, settings: settings)
        }
    }
}
