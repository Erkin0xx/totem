import Foundation

/// Surveillance réelle des sites (décision 013).
///
/// - Une boucle à la minute ; `SitePolicy` décide ce qui est dû : chaque site toutes les 15 min par défaut,
///   2 min après un premier échec pour confirmer, chaque domaine une fois par jour au plus (RDAP).
/// - Rien pendant Bonne nuit ; en arrière-plan l'app est suspendue et la boucle avec elle.
/// - Un tour à la fois : un Vérifier touché pendant un tour attend la fin du tour en cours.
/// - La mémoire (`SiteMonitorMemory`) est persistée : un redémarrage ne renvoie ni chute ni alerte d'échéance.
@MainActor
@Observable
final class LiveSiteMonitorService: SiteMonitorService {
    static let memoryKey = "sites-memory"

    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.ok
    private(set) var statuses: [SiteStatus] = []
    private(set) var isChecking = false
    private(set) var lastRun: Date?

    @ObservationIgnored private(set) var memory: SiteMonitorMemory
    @ObservationIgnored private var host: (any SiteMonitorHost)?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var running: Task<Void, Never>?

    private let prober: any SiteProbing
    private let http: any HTTPTransport
    private let clock: any AppClock
    private let time: TimeContext
    private let store: any LocalStore
    private let settings: SettingsStore

    init(prober: any SiteProbing, http: any HTTPTransport, clock: any AppClock, time: TimeContext,
         store: any LocalStore, settings: SettingsStore) {
        self.prober = prober
        self.http = http
        self.clock = clock
        self.time = time
        self.store = store
        self.settings = settings
        memory = store.load(SiteMonitorMemory.self, key: Self.memoryKey) ?? SiteMonitorMemory()
        reconfigure()
    }

    private var sites: [MonitoredSite] { settings.value.work.sites }

    func start(host: any SiteMonitorHost) {
        self.host = host
        reconfigure()
        guard loop == nil else { return }
        let clock = self.clock
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.run(force: false)
                do { try await clock.sleep(for: .seconds(SitePolicy.tick)) } catch { return }
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    func checkNow() async {
        await run(force: true)
    }

    func reconfigure() {
        SiteRules.prune(&memory, sites: sites)
        statuses = sites.map { SiteRules.status(for: $0, memory: memory) }
        health = sites.isEmpty ? .notConfigured("Ajouter des sites dans Réglages, Travail.") : .ok
    }

    /// Un tour : les vérifications dues, puis les alertes, la lampe et l'enregistrement.
    func run(force: Bool) async {
        if running != nil {
            guard force else { return }
            while let current = running { await current.value }
        }
        let task = Task {
            await self.performRun(force: force)
            self.running = nil
        }
        running = task
        await task.value
    }

    private func performRun(force: Bool) async {
        guard let host else { return }
        guard SitePolicy.isAllowed(SiteCheckContext(isGoodNight: host.isGoodNight)) else { return }
        reconfigure()
        let now = clock.now
        let checkMinutes = settings.value.work.checkMinutes
        let due = sites.filter { force || SitePolicy.isDue(memory.sites[$0.id.uuidString], now: now, checkMinutes: checkMinutes) }
        var domainsDue = Array(Set(sites.compactMap(SiteRules.domain(of:))))
            .sorted()
            .filter { SitePolicy.isDomainDue(memory.domains[$0], now: now) }
        domainsDue = Array(domainsDue.prefix(SitePolicy.maxDomainsPerRun))
        guard !due.isEmpty || !domainsDue.isEmpty else {
            await applyLamp(host: host)
            return
        }

        isChecking = true
        defer { isChecking = false }
        var events: [SiteEvent] = []

        var results: [(MonitoredSite, SiteProbeResult)] = []
        for site in due {
            let result = await prober.probe(site.url, timeout: SitePolicy.requestTimeout)
            guard !Task.isCancelled else { return }
            results.append((site, result))
        }
        let localOutage = SiteRules.isLikelyLocalOutage(results.map(\.1))
        if localOutage {
            Log.work.notice("Sites : tous injoignables en même temps, réseau de la maison suspecté, échecs non comptés")
        }
        let checkedAt = clock.now
        for (site, result) in results {
            var record = memory.sites[site.id.uuidString] ?? SiteRecord()
            var counted = result
            if localOutage { counted.failure = .deviceOffline }
            if let event = SiteRules.apply(counted, to: &record, site: site, now: checkedAt) {
                events.append(event)
            }
            memory.sites[site.id.uuidString] = record
            log(site: site, result: counted)
        }

        for domain in domainsDue {
            await checkDomain(domain)
        }

        for site in sites {
            guard var record = memory.sites[site.id.uuidString] else { continue }
            if let event = SiteRules.certificateAlert(&record, site: site, now: checkedAt, time: time) {
                events.append(event)
            }
            memory.sites[site.id.uuidString] = record
        }
        for domain in Set(sites.compactMap(SiteRules.domain(of:))).sorted() {
            guard var record = memory.domains[domain] else { continue }
            if let event = SiteRules.domainAlert(&record, domain: domain, now: checkedAt, time: time) {
                events.append(event)
            }
            memory.domains[domain] = record
        }

        lastRun = checkedAt
        save()
        statuses = sites.map { SiteRules.status(for: $0, memory: memory) }
        await applyLamp(host: host)
        await notify(events, host: host, now: checkedAt)
    }

    private func checkDomain(_ domain: String) async {
        var record = memory.domains[domain] ?? DomainRecord()
        record.checkedAt = clock.now
        var request = URLRequest(url: RDAPDecoding.url(for: domain), timeoutInterval: 15)
        request.setValue("application/rdap+json, application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await http.data(for: request)
            switch response.statusCode {
            case 200..<300:
                let expiry = try RDAPDecoding.expiration(from: data)
                record.expiry = expiry
                record.isUnsupported = expiry == nil
            case 404:
                record.isUnsupported = true
            default:
                throw HTTPError.status(response.statusCode, nil)
            }
            let expiryText = record.expiry.map { time.iso8601($0) } ?? "inconnue"
            Log.work.info("RDAP \(domain, privacy: .public) : expiration \(expiryText, privacy: .public)")
        } catch {
            Log.work.error("RDAP \(domain, privacy: .public) indisponible : \(error.localizedDescription, privacy: .public)")
        }
        memory.domains[domain] = record
    }

    // MARK: Lampe

    private func applyLamp(host: any SiteMonitorHost) async {
        let hue = host.hue
        let anyDown = memory.sites.values.contains(where: \.isDown)
        let action = SiteRules.lampAction(anyDown: anyDown, memory: memory.alertLamp,
                                          alertLightId: settings.value.work.alertLightId, chargerId: hue.chargerPlugId,
                                          lights: hue.lights, isAbsent: host.isAbsent)
        switch action {
        case .none:
            return
        case .turnRed(let id):
            guard let light = hue.light(id) else { return }
            let snapshot = hue.snapshot([id])
            do {
                try await hue.setLight(id, HueMapping.restricted(SiteRules.alertPatch, to: light))
                memory.alertLamp = snapshot
                Log.work.notice("Sites : lampe d'alerte au rouge")
            } catch {
                Log.work.error("Sites : lampe d'alerte injoignable : \(error.localizedDescription, privacy: .public)")
            }
        case .restore(let snapshot):
            do {
                try await hue.restore(snapshot)
                Log.work.info("Sites : lampe d'alerte rendue")
            } catch {
                Log.work.error("Sites : lampe d'alerte non rendue : \(error.localizedDescription, privacy: .public)")
            }
            memory.alertLamp = nil
        case .forget:
            memory.alertLamp = nil
            Log.work.info("Sites : lampe d'alerte éteinte entre-temps, laissée telle quelle")
        }
        save()
    }

    // MARK: Notifications

    private func notify(_ events: [SiteEvent], host: any SiteMonitorHost, now: Date) async {
        let format = FrenchFormat(time: time)
        for event in events {
            let message = SiteRules.message(for: event, format: format, now: now)
            do {
                try await host.notifier.send(message)
            } catch {
                Log.notifications.error("Alerte de site non envoyée : \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func save() {
        do {
            try store.save(memory, key: Self.memoryKey)
        } catch {
            Log.storage.error("Mémoire des sites non enregistrée : \(error.localizedDescription, privacy: .public)")
        }
    }

    private func log(site: MonitoredSite, result: SiteProbeResult) {
        let code = result.statusCode.map(String.init) ?? "-"
        let ms = result.responseTime.map { String(Int($0 * 1000)) } ?? "-"
        if let failure = result.failure {
            Log.work.notice("Site \(site.label, privacy: .public) : échec \(failure.text, privacy: .public), code \(code, privacy: .public)")
        } else {
            Log.work.info("Site \(site.label, privacy: .public) : \(code, privacy: .public) en \(ms, privacy: .public) ms")
        }
    }
}
