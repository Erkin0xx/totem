import Foundation

/// Contexte d'exécution de la surveillance.
struct SiteCheckContext: Equatable, Sendable {
    var isGoodNight: Bool
}

/// Cadence de la surveillance des sites : économe, au premier plan seulement.
enum SitePolicy {
    static let defaultCheckMinutes = 15
    static let checkRange = 5...60
    /// Après un premier échec, la confirmation arrive vite plutôt qu'au tour suivant.
    static let confirmDelay: TimeInterval = 120
    /// Un site est déclaré tombé au deuxième échec de suite.
    static let failuresBeforeDown = 2
    static let requestTimeout: TimeInterval = 15
    /// RDAP : une interrogation par domaine et par jour au plus, réussie ou non.
    static let domainInterval: TimeInterval = 24 * 3600
    /// rdap.org limite à 10 requêtes en 10 s : au plus 5 domaines par tour, le reste au tour suivant.
    static let maxDomainsPerRun = 5
    static let expiryWarning: TimeInterval = 14 * 24 * 3600
    /// Le moteur se réveille chaque minute ; la cadence décide de ce qui part vraiment.
    static let tick: TimeInterval = 60

    static func clampedMinutes(_ minutes: Int) -> Int {
        min(checkRange.upperBound, max(checkRange.lowerBound, minutes))
    }

    /// Jamais pendant Bonne nuit. En arrière-plan l'app est suspendue : la boucle ne tourne pas.
    static func isAllowed(_ context: SiteCheckContext) -> Bool {
        !context.isGoodNight
    }

    static func isDue(_ record: SiteRecord?, now: Date, checkMinutes: Int) -> Bool {
        guard let record, let last = record.lastCheck else { return true }
        let interval = record.consecutiveFailures == 1 && !record.isDown
            ? confirmDelay
            : TimeInterval(clampedMinutes(checkMinutes) * 60)
        return now.timeIntervalSince(last) >= interval
    }

    static func isDomainDue(_ record: DomainRecord?, now: Date) -> Bool {
        guard let checkedAt = record?.checkedAt else { return true }
        return now.timeIntervalSince(checkedAt) >= domainInterval
    }
}

enum SiteRules {
    // MARK: Adresses

    /// Adresse saisie ramenée à une URL HTTPS : « client.fr » donne `https://client.fr`, `http://` passe en
    /// `https://`. Nil sans hôte plausible.
    static func normalize(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if text.lowercased().hasPrefix("http://") {
            text = "https://" + text.dropFirst(7)
        } else if !text.lowercased().hasPrefix("https://") {
            guard !text.contains("://") else { return nil }
            text = "https://" + text
        }
        guard var components = URLComponents(string: text), let host = components.host?.lowercased(),
              host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
        components.scheme = "https"
        components.host = host
        if components.path.isEmpty { components.path = "/" }
        return components.url
    }

    /// Suffixes publics à deux niveaux courants : le domaine enregistré prend alors trois étiquettes.
    static let twoLevelSuffixes: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk", "me.uk", "com.au", "net.au", "org.au", "co.nz", "co.jp", "com.br",
        "com.es", "com.fr", "asso.fr", "nom.fr", "gouv.fr", "tm.fr", "co.za", "com.mx", "com.tr", "co.in",
    ]

    /// Domaine enregistré d'un hôte, pour RDAP : `www.client.fr` donne `client.fr`. Nil pour une adresse IP.
    static func registrableDomain(of host: String) -> String? {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let labels = host.split(separator: ".").map(String.init)
        guard labels.count >= 2, !labels.allSatisfy({ Int($0) != nil }), !host.contains(":") else { return nil }
        let lastTwo = labels.suffix(2).joined(separator: ".")
        if twoLevelSuffixes.contains(lastTwo) {
            guard labels.count >= 3 else { return nil }
            return labels.suffix(3).joined(separator: ".")
        }
        return lastTwo
    }

    static func domain(of site: MonitoredSite) -> String? {
        site.url.host().flatMap(registrableDomain(of:))
    }

    // MARK: Transitions

    /// Enregistre une vérification. Renvoie l'événement de bascule : tombé au deuxième échec de suite,
    /// rétabli au premier succès après une chute. Un échec dû au réseau de l'iPad ne compte pas.
    static func apply(_ result: SiteProbeResult, to record: inout SiteRecord, site: MonitoredSite,
                      now: Date) -> SiteEvent? {
        record.lastCheck = now
        if let expiry = result.certificateExpiry { record.certificateExpiry = expiry }
        if result.failure == .deviceOffline {
            record.lastFailure = .deviceOffline
            return nil
        }
        record.lastStatusCode = result.statusCode
        record.lastResponseTime = result.responseTime
        record.lastFailure = result.failure
        guard let failure = result.failure else {
            let wasDown = record.isDown
            let since = record.failingSince
            record.consecutiveFailures = 0
            record.isDown = false
            record.failingSince = nil
            return wasDown ? .recovered(site: site, downSince: since) : nil
        }
        record.consecutiveFailures += 1
        if record.failingSince == nil { record.failingSince = now }
        guard !record.isDown, record.consecutiveFailures >= SitePolicy.failuresBeforeDown else { return nil }
        record.isDown = true
        return .wentDown(site: site, failure: failure, since: record.failingSince ?? now)
    }

    /// Tous les sites vérifiés ensemble ont échoué au niveau du réseau : c'est sans doute la box de la
    /// maison, pas les sites. Il en faut au moins deux pour le dire.
    static func isLikelyLocalOutage(_ results: [SiteProbeResult]) -> Bool {
        results.count >= 2 && results.allSatisfy { $0.failure?.isNetworkLevel == true }
    }

    /// Certificat qui expire dans moins de 14 jours (ou déjà expiré) : une alerte par jour au plus.
    static func certificateAlert(_ record: inout SiteRecord, site: MonitoredSite, now: Date,
                                 time: TimeContext) -> SiteEvent? {
        guard let expiry = record.certificateExpiry, expiry.timeIntervalSince(now) < SitePolicy.expiryWarning else {
            return nil
        }
        let today = time.startOfDay(now)
        guard record.certificateAlertDay != today else { return nil }
        record.certificateAlertDay = today
        return .certificateExpiring(site: site, expiry: expiry)
    }

    static func domainAlert(_ record: inout DomainRecord, domain: String, now: Date, time: TimeContext) -> SiteEvent? {
        guard let expiry = record.expiry, expiry.timeIntervalSince(now) < SitePolicy.expiryWarning else { return nil }
        let today = time.startOfDay(now)
        guard record.alertDay != today else { return nil }
        record.alertDay = today
        return .domainExpiring(domain: domain, expiry: expiry)
    }

    // MARK: Lampe

    /// Une lampe choisie passe au rouge tant qu'un site est tombé, sauf la prise du chargeur, et pas pendant
    /// une absence (personne pour la voir). Au retour de tous les sites, elle retrouve son état d'avant si elle
    /// est encore allumée ; éteinte entre-temps, elle reste éteinte.
    static func lampAction(anyDown: Bool, memory: LightSnapshot?, alertLightId: Light.ID?, chargerId: Light.ID?,
                           lights: [Light], isAbsent: Bool) -> SiteLampAction {
        if anyDown {
            guard memory == nil, let id = alertLightId, id != chargerId, !isAbsent,
                  let light = lights.first(where: { $0.id == id }), light.isReachable else { return .none }
            return .turnRed(light.id)
        }
        guard let memory else { return .none }
        let ids = Set(memory.states.map(\.lightId))
        let stillOn = lights.contains { ids.contains($0.id) && $0.isOn }
        return stillOn ? .restore(memory) : .forget
    }

    static let alertPatch = LightPatch(on: true, brightness: 100, colorHex: "#FF0000", transitionMs: 400)

    // MARK: Messages

    static func message(for event: SiteEvent, format: FrenchFormat, now: Date) -> PushMessage {
        switch event {
        case .wentDown(let site, let failure, let since):
            return PushMessage(
                title: "Site tombé : \(site.label)",
                body: "\(failure.text) depuis \(format.clock(since)). Deux vérifications de suite ont échoué.",
                priority: .high,
                tags: ["rotating_light"],
                click: site.url,
                tag: "site-\(site.label)"
            )
        case .recovered(let site, let downSince):
            let duration = downSince.map { " après \(durationText(now.timeIntervalSince($0)))" } ?? ""
            return PushMessage(
                title: "Site rétabli : \(site.label)",
                body: "De nouveau en ligne\(duration).",
                tags: ["white_check_mark"],
                click: site.url,
                tag: "site-\(site.label)"
            )
        case .certificateExpiring(let site, let expiry):
            return PushMessage(
                title: "Certificat à renouveler : \(site.label)",
                body: expiryText(expiry, now: now, format: format, subject: "Le certificat"),
                tags: ["lock"],
                click: site.url,
                tag: "certificat-\(site.label)"
            )
        case .domainExpiring(let domain, let expiry):
            return PushMessage(
                title: "Domaine à renouveler : \(domain)",
                body: expiryText(expiry, now: now, format: format, subject: "Le domaine"),
                tags: ["globe_with_meridians"],
                tag: "domaine-\(domain)"
            )
        }
    }

    /// « Le certificat expire le 18 décembre, dans 10 jours. », « Le domaine a expiré le 2 décembre. »
    static func expiryText(_ expiry: Date, now: Date, format: FrenchFormat, subject: String) -> String {
        let days = format.time.daysBetween(now, expiry)
        if expiry <= now { return "\(subject) a expiré le \(format.dayMonth(expiry))." }
        switch days {
        case 0: return "\(subject) expire aujourd'hui à \(format.clock(expiry))."
        case 1: return "\(subject) expire demain."
        default: return "\(subject) expire le \(format.dayMonth(expiry)), dans \(days) jours."
        }
    }

    /// « 25 min », « 2 h 10 », « 3 j ».
    static func durationText(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        if hours < 48 {
            let rest = minutes % 60
            return rest == 0 ? "\(hours) h" : "\(hours) h \(String(format: "%02d", rest))"
        }
        return "\(hours / 24) j"
    }

    /// « 42 j », « 3 mois » : l'échéance d'un certificat ou d'un domaine en court.
    static func remainingText(until expiry: Date, now: Date, time: TimeContext) -> String {
        let days = time.daysBetween(now, expiry)
        if expiry <= now { return "expiré" }
        if days < 60 { return "\(days) j" }
        return "\(days / 30) mois"
    }

    // MARK: Affichage

    /// « 200 · 184 ms », « Erreur 503, à confirmer », « Délai dépassé depuis 13:40 ».
    static func stateText(_ status: SiteStatus, format: FrenchFormat) -> String {
        switch status.light {
        case .unknown:
            return status.failure == .deviceOffline ? "iPad hors ligne, vérification reportée" : "Pas encore vérifié"
        case .up:
            let code = status.statusCode.map(String.init) ?? "OK"
            guard let time = status.responseTime else { return code }
            return "\(code) · \(Int((time * 1000).rounded())) ms"
        case .suspect:
            return "\(status.failure?.text ?? "Échec"), à confirmer"
        case .down:
            let since = status.failingSince.map { " depuis \(format.clock($0))" } ?? ""
            return "\(status.failure?.text ?? "Hors service")\(since)"
        }
    }

    /// « Certificat 63 j · domaine 7 mois » ; `isWarning` sous 14 jours. Nil si rien n'est connu.
    static func expiryText(_ status: SiteStatus, now: Date, time: TimeContext) -> (text: String, isWarning: Bool)? {
        var parts: [String] = []
        var warning = false
        if let expiry = status.certificateExpiry {
            parts.append("Certificat \(remainingText(until: expiry, now: now, time: time))")
            warning = warning || expiry.timeIntervalSince(now) < SitePolicy.expiryWarning
        }
        if let expiry = status.domainExpiry {
            parts.append("\(parts.isEmpty ? "Domaine" : "domaine") \(remainingText(until: expiry, now: now, time: time))")
            warning = warning || expiry.timeIntervalSince(now) < SitePolicy.expiryWarning
        }
        guard !parts.isEmpty else { return nil }
        return (parts.joined(separator: " · "), warning)
    }

    static func status(for site: MonitoredSite, memory: SiteMonitorMemory) -> SiteStatus {
        let record = memory.sites[site.id.uuidString]
        let domain = domain(of: site)
        let light: SiteLight
        switch record {
        case nil: light = .unknown
        case let record?:
            if record.isDown {
                light = .down
            } else if record.consecutiveFailures > 0 {
                light = .suspect
            } else if record.lastCheck == nil || record.lastFailure == .deviceOffline && record.lastStatusCode == nil {
                light = .unknown
            } else {
                light = .up
            }
        }
        return SiteStatus(
            site: site,
            light: light,
            lastCheck: record?.lastCheck,
            statusCode: record?.lastStatusCode,
            responseTime: record?.lastResponseTime,
            failure: record?.lastFailure,
            failingSince: record?.failingSince,
            certificateExpiry: record?.certificateExpiry,
            domain: domain,
            domainExpiry: domain.flatMap { memory.domains[$0]?.expiry }
        )
    }

    /// Mémoire des sites retirés des Réglages oubliée ; domaines sans site oubliés aussi.
    static func prune(_ memory: inout SiteMonitorMemory, sites: [MonitoredSite]) {
        let ids = Set(sites.map(\.id.uuidString))
        memory.sites = memory.sites.filter { ids.contains($0.key) }
        let domains = Set(sites.compactMap(domain(of:)))
        memory.domains = memory.domains.filter { domains.contains($0.key) }
    }
}
