import CryptoKit
import Foundation

/// Envoi Web Push direct de l'iPad vers l'iPhone appairé (décision 008). Les logs ne citent que
/// l'hôte du service push : ni adresse d'abonnement, ni clé, ni JWT.
@MainActor
@Observable
final class LiveWebPushNotifier: NotifierService {
    static let historyLimit = 20
    static let notPairedMessage = "iPhone à appairer : Réglages, iPhone, Notifications."

    let mode = ServiceMode.live
    private(set) var health: ServiceHealth = .loading
    private(set) var recentMessages: [PushMessage] = []

    @ObservationIgnored private let keys: WebPushKeyStore
    @ObservationIgnored private let http: any HTTPTransport
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private var vapidKey: P256.Signing.PrivateKey?
    @ObservationIgnored private var stored: StoredPushSubscription?

    init(secrets: any SecretStore, http: any HTTPTransport, clock: any AppClock) {
        keys = WebPushKeyStore(secrets: secrets)
        self.http = http
        self.clock = clock
        reloadConfiguration()
    }

    var isConfigured: Bool { vapidKey != nil && stored != nil && stored?.expiredAt == nil }

    func reloadConfiguration() {
        vapidKey = keys.vapidKey()
        stored = keys.subscription()
        if vapidKey == nil || stored == nil {
            health = .notConfigured(Self.notPairedMessage)
        } else if stored?.expiredAt != nil {
            health = .notConfigured(WebPushError.expired.localizedDescription)
        } else {
            health = .ok
        }
    }

    func send(_ message: PushMessage) async throws {
        guard let vapidKey, let stored else {
            Log.notifications.info("Web Push non appairé, message non envoyé : \(message.title, privacy: .public)")
            throw WebPushError.notPaired
        }
        guard stored.expiredAt == nil else {
            Log.notifications.info("Web Push expiré, message non envoyé : \(message.title, privacy: .public)")
            throw WebPushError.expired
        }
        let host = stored.subscription.endpoint.host ?? "?"
        let request = try WebPushRequestBuilder.request(for: message, subscription: stored.subscription,
                                                        vapidKey: vapidKey, now: clock.now)
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await http.data(for: request)
        } catch {
            health = .degraded("Dernier envoi en échec : \(error.localizedDescription)")
            Log.notifications.error("Web Push vers \(host, privacy: .public) en échec, \(message.title, privacy: .public) : \(error.localizedDescription, privacy: .public)")
            throw error
        }

        switch WebPushResponse.outcome(status: response.statusCode, body: data) {
        case .delivered:
            health = .ok
            Log.notifications.info("Web Push envoyé à \(host, privacy: .public) : \(message.title, privacy: .public)")
            recentMessages.insert(message, at: 0)
            if recentMessages.count > Self.historyLimit { recentMessages.removeLast() }
        case .expired:
            let now = clock.now
            let endpoint = stored.subscription.endpoint
            do {
                try keys.markExpired(endpoint: endpoint, at: now)
            } catch {
                Log.notifications.error("Expiration non enregistrée : \(error.localizedDescription, privacy: .public)")
            }
            // Relecture : un réappairage pendant l'envoi a pu remplacer l'abonnement visé.
            reloadConfiguration()
            if self.stored?.subscription.endpoint == endpoint {
                if self.stored?.expiredAt == nil {
                    self.stored?.expiredAt = now
                    health = .notConfigured(WebPushError.expired.localizedDescription)
                }
                Log.notifications.error("Abonnement Web Push expiré chez \(host, privacy: .public), statut \(response.statusCode)")
            } else {
                Log.notifications.info("Statut \(response.statusCode) d'un ancien abonnement chez \(host, privacy: .public), appairage actuel conservé")
            }
            throw WebPushError.expired
        case .rejected(let status, let reason):
            let error = WebPushError.rejected(status, reason)
            health = .degraded(error.localizedDescription)
            Log.notifications.error("Web Push refusé par \(host, privacy: .public), statut \(status), motif \(reason ?? "aucun", privacy: .public)")
            throw error
        }
    }
}
