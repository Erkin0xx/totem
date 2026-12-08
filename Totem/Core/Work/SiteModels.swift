import Foundation

/// Raison d'un échec de vérification.
enum SiteFailure: Codable, Hashable, Sendable {
    /// Code HTTP hors 2xx et 3xx.
    case http(Int)
    case timeout
    /// Hôte introuvable ou connexion refusée.
    case unreachable
    /// Certificat refusé (expiré, autre nom, autorité inconnue).
    case certificate
    /// L'iPad lui-même n'a pas de réseau : ne compte pas contre le site.
    case deviceOffline
    case other(String)

    var text: String {
        switch self {
        case .http(let code): "Erreur \(code)"
        case .timeout: "Délai dépassé"
        case .unreachable: "Injoignable"
        case .certificate: "Certificat refusé"
        case .deviceOffline: "iPad hors ligne"
        case .other(let reason): reason
        }
    }

    /// Échec au niveau du réseau, qui peut venir de la box de la maison plutôt que du site.
    var isNetworkLevel: Bool {
        switch self {
        case .timeout, .unreachable, .deviceOffline: true
        case .http, .certificate, .other: false
        }
    }
}

/// Résultat brut d'une vérification HTTPS.
struct SiteProbeResult: Hashable, Sendable {
    var statusCode: Int?
    /// Temps jusqu'aux en-têtes de la réponse.
    var responseTime: TimeInterval?
    /// Fin de validité du certificat présenté par le serveur, lue pendant l'évaluation de confiance.
    var certificateExpiry: Date?
    var failure: SiteFailure?

    var isUp: Bool { failure == nil }
}

/// Mémoire d'un site, persistée.
struct SiteRecord: Codable, Hashable, Sendable {
    var lastCheck: Date?
    var lastStatusCode: Int?
    var lastResponseTime: TimeInterval?
    var lastFailure: SiteFailure?
    var consecutiveFailures = 0
    var isDown = false
    /// Heure du premier échec de la série en cours.
    var failingSince: Date?
    var certificateExpiry: Date?
    /// Jour (minuit) de la dernière alerte de certificat.
    var certificateAlertDay: Date?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastCheck = c.value(.lastCheck, default: nil)
        lastStatusCode = c.value(.lastStatusCode, default: nil)
        lastResponseTime = c.value(.lastResponseTime, default: nil)
        lastFailure = c.value(.lastFailure, default: nil)
        consecutiveFailures = c.value(.consecutiveFailures, default: 0)
        isDown = c.value(.isDown, default: false)
        failingSince = c.value(.failingSince, default: nil)
        certificateExpiry = c.value(.certificateExpiry, default: nil)
        certificateAlertDay = c.value(.certificateAlertDay, default: nil)
    }
}

/// Mémoire d'un domaine (RDAP), partagée par les sites du même domaine.
struct DomainRecord: Codable, Hashable, Sendable {
    var expiry: Date?
    /// Dernière tentative, réussie ou non : une par jour au plus.
    var checkedAt: Date?
    /// Le registre ne publie pas de RDAP pour ce domaine, ou pas de date d'expiration.
    var isUnsupported = false
    var alertDay: Date?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        expiry = c.value(.expiry, default: nil)
        checkedAt = c.value(.checkedAt, default: nil)
        isUnsupported = c.value(.isUnsupported, default: false)
        alertDay = c.value(.alertDay, default: nil)
    }
}

/// Mémoire de la surveillance, persistée pour qu'un redémarrage ne renvoie pas les mêmes alertes.
struct SiteMonitorMemory: Codable, Hashable, Sendable {
    /// Clé : identifiant du site.
    var sites: [String: SiteRecord] = [:]
    /// Clé : domaine enregistré (« client.fr »).
    var domains: [String: DomainRecord] = [:]
    /// État de la lampe d'alerte avant le rouge, à rendre au retour du site.
    var alertLamp: LightSnapshot?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sites = c.value(.sites, default: [:])
        domains = c.value(.domains, default: [:])
        alertLamp = c.value(.alertLamp, default: nil)
    }
}

/// Voyant d'un site.
enum SiteLight: Hashable, Sendable {
    case unknown
    case up
    /// Un échec, à confirmer à la vérification suivante.
    case suspect
    case down
}

/// Ce que la carte affiche pour un site.
struct SiteStatus: Identifiable, Hashable, Sendable {
    var site: MonitoredSite
    var light: SiteLight
    var lastCheck: Date?
    var statusCode: Int?
    var responseTime: TimeInterval?
    var failure: SiteFailure?
    var failingSince: Date?
    var certificateExpiry: Date?
    var domain: String?
    var domainExpiry: Date?

    var id: UUID { site.id }
}

/// Événement à signaler sur l'iPhone.
enum SiteEvent: Hashable, Sendable {
    case wentDown(site: MonitoredSite, failure: SiteFailure, since: Date)
    case recovered(site: MonitoredSite, downSince: Date?)
    case certificateExpiring(site: MonitoredSite, expiry: Date)
    case domainExpiring(domain: String, expiry: Date)
}

/// Action sur la lampe d'alerte.
enum SiteLampAction: Hashable, Sendable {
    case none
    case turnRed(Light.ID)
    case restore(LightSnapshot)
    /// La lampe a été éteinte entre-temps (Bonne nuit, à la main) : on ne la rallume pas.
    case forget
}
