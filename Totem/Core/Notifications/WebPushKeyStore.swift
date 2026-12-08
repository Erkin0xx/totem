import CryptoKit
import Foundation

extension SecretKey {
    /// Clé privée VAPID de l'iPad, base64url de sa forme brute (32 octets). Elle ne quitte jamais l'iPad.
    static let webPushVAPIDPrivateKey = SecretKey(rawValue: "push.vapidPrivateKey")
    /// Abonnement de l'iPhone (JSON de `StoredPushSubscription`).
    static let webPushSubscription = SecretKey(rawValue: "push.subscription")
}

struct StoredPushSubscription: Codable, Equatable, Sendable {
    var subscription: PushSubscription
    var pairedAt: Date
    /// Posé quand le service push répond 404 ou 410 ; gardé après un redémarrage.
    var expiredAt: Date?
}

/// Lien vers la PWA avec la clé publique VAPID dans le fragment, jamais envoyé au serveur.
enum PushPairingLink {
    static let pwa = URL(string: VAPID.subject)!

    static func url(publicKey: String) -> URL {
        URL(string: "\(VAPID.subject)#k=\(publicKey)")!
    }
}

/// Clés et abonnement Web Push rangés dans le trousseau.
struct WebPushKeyStore: Sendable {
    let secrets: any SecretStore

    func vapidKey() -> P256.Signing.PrivateKey? {
        guard let text = secrets.string(for: .webPushVAPIDPrivateKey) else { return nil }
        guard let raw = Base64URL.decode(text), let key = try? P256.Signing.PrivateKey(rawRepresentation: raw) else {
            Log.notifications.error("Clé VAPID illisible dans le trousseau")
            return nil
        }
        return key
    }

    /// Crée la clé à la première ouverture des réglages, puis la relit.
    @discardableResult
    func ensureVAPIDKey() throws -> P256.Signing.PrivateKey {
        if let key = vapidKey() { return key }
        return try regenerateVAPIDKey()
    }

    /// Nouvelle paire de clés. L'abonnement existant a été créé avec l'ancienne clé publique : le
    /// service push le refuserait, il est donc oublié.
    @discardableResult
    func regenerateVAPIDKey() throws -> P256.Signing.PrivateKey {
        let key = P256.Signing.PrivateKey()
        try secrets.set(nil, for: .webPushSubscription)
        try secrets.set(Base64URL.encode(key.rawRepresentation), for: .webPushVAPIDPrivateKey)
        Log.notifications.info("Nouvelle clé VAPID générée, appairage effacé")
        return key
    }

    func publicKey() -> String? {
        vapidKey().map(VAPID.publicKey(of:))
    }

    func subscription() -> StoredPushSubscription? {
        guard let text = secrets.string(for: .webPushSubscription) else { return nil }
        guard let stored = try? JSONDecoder().decode(StoredPushSubscription.self, from: Data(text.utf8)) else {
            Log.notifications.error("Abonnement Web Push illisible dans le trousseau")
            return nil
        }
        return stored
    }

    func pair(_ subscription: PushSubscription, at date: Date) throws {
        try save(StoredPushSubscription(subscription: subscription, pairedAt: date))
    }

    /// Ne marque que l'abonnement de `endpoint` : un 410 arrivé après un réappairage vise l'ancien
    /// abonnement et ne doit pas condamner le nouveau. Renvoie vrai si l'abonnement stocké est marqué.
    @discardableResult
    func markExpired(endpoint: URL, at date: Date) throws -> Bool {
        guard var stored = subscription(), stored.subscription.endpoint == endpoint else { return false }
        guard stored.expiredAt == nil else { return true }
        stored.expiredAt = date
        try save(stored)
        return true
    }

    func forget() throws {
        try secrets.set(nil, for: .webPushSubscription)
    }

    private func save(_ stored: StoredPushSubscription) throws {
        let data = try JSONEncoder().encode(stored)
        try secrets.set(String(decoding: data, as: UTF8.self), for: .webPushSubscription)
    }
}
