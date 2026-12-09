import CryptoKit
import Foundation

/// Abonnement Web Push de l'iPhone : qui le détient peut écrire sur l'iPhone, d'où le trousseau.
struct PushSubscription: Codable, Equatable, Sendable {
    var endpoint: URL
    /// Clé publique P-256 de l'iPhone, forme non compressée (65 octets).
    var p256dh: Data
    /// Secret d'authentification (16 octets).
    var auth: Data
}

enum WebPushError: LocalizedError, Equatable {
    case notPaired
    case expired
    case insecureEndpoint
    case unknownPushService(String)
    case invalidSubscription
    case rejected(Int, String?)

    var errorDescription: String? {
        switch self {
        case .notPaired:
            "iPhone non appairé : Réglages, iPhone, Notifications."
        case .expired:
            "Abonnement expiré : réappaire l'iPhone dans Réglages, iPhone, Notifications."
        case .insecureEndpoint:
            "Adresse d'abonnement refusée : seules les adresses https sont acceptées."
        case .unknownPushService(let host):
            PushEndpoint.unknownHostMessage(host)
        case .invalidSubscription:
            "Abonnement illisible : réappaire l'iPhone."
        case .rejected(403, let reason):
            "Signature VAPID refusée (403\(Self.detail(reason))). Si cela continue, régénère les clés et réappaire l'iPhone."
        case .rejected(413, _):
            "Message trop gros pour Web Push (413)."
        case .rejected(429, _):
            "Trop d'envois, le service push demande de patienter (429)."
        case .rejected(let status, let reason):
            "Le service push a refusé le message (\(status)\(Self.detail(reason)))."
        }
    }

    private static func detail(_ reason: String?) -> String {
        reason.map { ", \($0)" } ?? ""
    }
}

/// Texte d'appairage produit par la PWA : `totem-push:v1:` suivi du JSON de l'abonnement en
/// base64url. Le JSON reprend `PushSubscription.toJSON()` du navigateur (`endpoint`, `keys.p256dh`,
/// `keys.auth`) plus `k`, la clé publique VAPID avec laquelle l'iPhone s'est abonné.
enum PushPairing {
    static let prefix = "totem-push:"
    static let version = "v1"

    enum Failure: LocalizedError, Equatable {
        case empty
        case wrongPrefix
        case unsupportedVersion(String)
        case invalidEncoding
        case invalidJSON
        case missingField(String)
        case insecureEndpoint
        case unknownPushService(String)
        case invalidKey(String)
        case serverKeyMismatch

        var errorDescription: String? {
            switch self {
            case .empty:
                "Colle d'abord le texte d'appairage affiché par la PWA."
            case .wrongPrefix:
                "Ce n'est pas un texte d'appairage Totem : il doit commencer par « totem-push:v1: »."
            case .unsupportedVersion(let version):
                "Version d'appairage « \(version) » inconnue : mets Totem à jour."
            case .invalidEncoding:
                "Texte d'appairage abîmé (base64 illisible) : copie-le à nouveau en entier."
            case .invalidJSON:
                "Texte d'appairage abîmé (contenu illisible) : copie-le à nouveau en entier."
            case .missingField(let field):
                "Texte d'appairage incomplet : il manque « \(field) »."
            case .insecureEndpoint:
                "Adresse d'abonnement refusée : seules les adresses https sont acceptées."
            case .unknownPushService(let host):
                PushEndpoint.unknownHostMessage(host)
            case .invalidKey(let field):
                "Clé « \(field) » invalide dans le texte d'appairage."
            case .serverKeyMismatch:
                "L'iPhone s'est abonné avec une ancienne clé de l'iPad : rescanne le QR code, réactive les notifications dans la PWA puis recolle le texte."
            }
        }
    }

    private struct Content: Codable {
        struct Keys: Codable {
            var p256dh: String?
            var auth: String?
        }

        var endpoint: String?
        var keys: Keys?
        var k: String?
    }

    /// - Parameter serverKey: clé publique VAPID actuelle de l'iPad, comparée à `k`.
    static func parse(_ text: String, serverKey: String? = nil) throws -> PushSubscription {
        let compact = text.filter { !$0.isWhitespace }
        guard !compact.isEmpty else { throw Failure.empty }
        guard compact.hasPrefix(prefix) else { throw Failure.wrongPrefix }
        let rest = compact.dropFirst(prefix.count)
        guard let separator = rest.firstIndex(of: ":") else { throw Failure.wrongPrefix }
        let version = String(rest[..<separator])
        guard version == Self.version else { throw Failure.unsupportedVersion(version) }
        guard let data = Base64URL.decode(String(rest[rest.index(after: separator)...])) else {
            throw Failure.invalidEncoding
        }
        guard let content = try? JSONDecoder().decode(Content.self, from: data) else { throw Failure.invalidJSON }

        guard let endpointText = content.endpoint?.nonEmptyTrimmed else { throw Failure.missingField("endpoint") }
        guard let p256dhText = content.keys?.p256dh?.nonEmptyTrimmed else { throw Failure.missingField("keys.p256dh") }
        guard let authText = content.keys?.auth?.nonEmptyTrimmed else { throw Failure.missingField("keys.auth") }
        // Obligatoire en v1 : sans elle, un abonnement fait avec d'anciennes clés passerait jusqu'au 403.
        guard let usedKey = content.k?.nonEmptyTrimmed else { throw Failure.missingField("k") }

        guard let endpoint = URL(string: endpointText) else { throw Failure.insecureEndpoint }
        switch PushEndpoint.problem(with: endpoint) {
        case .insecure?: throw Failure.insecureEndpoint
        case .unknownHost(let host)?: throw Failure.unknownPushService(host)
        case nil: break
        }
        guard let p256dh = Base64URL.decode(p256dhText),
              (try? P256.KeyAgreement.PublicKey(x963Representation: p256dh)) != nil, p256dh.count == 65 else {
            throw Failure.invalidKey("p256dh")
        }
        guard let auth = Base64URL.decode(authText), auth.count == 16 else { throw Failure.invalidKey("auth") }
        if let serverKey, usedKey != serverKey {
            throw Failure.serverKeyMismatch
        }
        return PushSubscription(endpoint: endpoint, p256dh: p256dh, auth: auth)
    }

    /// Format produit par la PWA, utile aux tests et à la vérification d'un appairage.
    static func text(for subscription: PushSubscription, serverKey: String) -> String {
        let content = Content(endpoint: subscription.endpoint.absoluteString,
                              keys: .init(p256dh: Base64URL.encode(subscription.p256dh), auth: Base64URL.encode(subscription.auth)),
                              k: serverKey)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = (try? encoder.encode(content)) ?? Data()
        return "\(prefix)\(version):\(Base64URL.encode(data))"
    }
}

/// Adresses d'abonnement acceptées : celles des services push connus, en https sur le port standard.
/// Un texte d'appairage forgé ne doit pas faire envoyer l'iPad vers n'importe quel serveur.
enum PushEndpoint {
    enum Problem: Equatable {
        case insecure
        case unknownHost(String)
    }

    /// Apple pour l'iPhone ; Google et Mozilla pour les essais depuis un navigateur d'ordinateur.
    static let exactHosts: Set<String> = ["fcm.googleapis.com"]
    static let hostSuffixes = [".push.apple.com", ".push.services.mozilla.com"]

    static func problem(with endpoint: URL) -> Problem? {
        guard let components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(), !host.isEmpty,
              components.user == nil, components.password == nil,
              components.port == nil || components.port == 443 else { return .insecure }
        let known = exactHosts.contains(host) || hostSuffixes.contains { host.hasSuffix($0) && host.count > $0.count }
        return known ? nil : .unknownHost(host)
    }

    static func unknownHostMessage(_ host: String) -> String {
        "Service push inconnu (\(host)) : seuls ceux d'Apple, de Google et de Mozilla sont acceptés."
    }
}

/// Charge utile JSON lue par le service worker de la PWA.
struct WebPushPayload: Encodable, Equatable {
    struct Action: Encodable, Equatable {
        var label: String
        var url: String
        var kind: String?
    }

    struct Shortcut: Encodable, Equatable {
        var name: String
        var url: String
        var description: String
    }

    var title: String
    var body: String
    var url: String?
    var tag: String?
    var actions: [Action]
    /// Absent du JSON pour un message ordinaire : la PWA ne remplace sa liste que si le champ est là,
    /// vide compris (liste retirée).
    var shortcuts: [Shortcut]?

    init(_ message: PushMessage) {
        title = message.title
        body = message.body
        url = message.click?.absoluteString
        tag = message.tag?.nonEmptyTrimmed
        actions = message.actions.map { Action(label: $0.label, url: $0.url.absoluteString, kind: $0.kind?.rawValue) }
        shortcuts = message.shortcuts?.map {
            Shortcut(name: $0.name, url: $0.url.absoluteString, description: $0.summary)
        }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// JSON qui tient en `maxBytes` : le corps est raccourci (points de suspension) avant le titre.
    static func encode(_ message: PushMessage, maxBytes: Int = WebPushEncryption.maxPlaintextLength) throws -> Data {
        var payload = WebPushPayload(message)
        let data = try payload.encoded()
        guard data.count > maxBytes else { return data }
        if let fitted = try payload.fitting(\.body, maxBytes: maxBytes) {
            return fitted
        }
        payload.body = ""
        if let fitted = try payload.fitting(\.title, maxBytes: maxBytes) {
            return fitted
        }
        payload.title = ""
        payload.actions = []
        return try payload.encoded()
    }

    /// Plus long début du champ, suivi de « … », qui tient dans `maxBytes`. L'échappement JSON
    /// (guillemets, retours à la ligne) empêche de calculer la coupe octet par octet : recherche
    /// dichotomique sur le nombre de caractères gardés.
    private func fitting(_ field: WritableKeyPath<WebPushPayload, String>, maxBytes: Int) throws -> Data? {
        let characters = Array(self[keyPath: field])
        var candidate = self
        func encoded(keeping count: Int) throws -> Data {
            candidate[keyPath: field] = String(characters.prefix(count)) + "\u{2026}"
            return try candidate.encoded()
        }
        guard try encoded(keeping: 0).count <= maxBytes else { return nil }
        var low = 0
        var high = characters.count
        while low < high {
            let middle = (low + high + 1) / 2
            if try encoded(keeping: middle).count <= maxBytes {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return try encoded(keeping: low)
    }
}

/// Construction de la requête vers l'adresse d'abonnement (RFC 8030, 8291, 8292).
enum WebPushRequestBuilder {
    /// Au-delà, un message sur un iPhone resté hors ligne n'a plus de sens.
    static let defaultTTL = 12 * 3600


    static func urgency(for priority: PushPriority) -> String {
        switch priority {
        case .min: "very-low"
        case .low: "low"
        case .normal: "normal"
        case .high, .urgent: "high"
        }
    }

    /// En-tête `Topic` : 32 caractères au plus de l'alphabet base64url (RFC 8030 §5.4), sinon rien.
    static func topic(for tag: String?) -> String? {
        guard let tag = tag?.nonEmptyTrimmed, tag.count <= 32, tag.unicodeScalars.allSatisfy(Base64URL.isAlphabet) else {
            return nil
        }
        return tag
    }

    static func request(
        for message: PushMessage,
        subscription: PushSubscription,
        vapidKey: P256.Signing.PrivateKey,
        now: Date,
        ttl: Int = defaultTTL,
        salt: Data = WebPushEncryption.randomSalt(),
        ephemeralKey: P256.KeyAgreement.PrivateKey = P256.KeyAgreement.PrivateKey()
    ) throws -> URLRequest {
        switch PushEndpoint.problem(with: subscription.endpoint) {
        case .insecure?: throw WebPushError.insecureEndpoint
        case .unknownHost(let host)?: throw WebPushError.unknownPushService(host)
        case nil: break
        }
        let plaintext = try WebPushPayload.encode(message)
        let body: Data
        do {
            body = try WebPushEncryption.encrypt(plaintext, userAgentPublicKey: subscription.p256dh,
                                                 authSecret: subscription.auth, salt: salt, ephemeralKey: ephemeralKey)
        } catch is WebPushEncryption.Failure {
            throw WebPushError.invalidSubscription
        }
        let token = try VAPID.token(endpoint: subscription.endpoint, key: vapidKey, now: now)

        var request = URLRequest(url: subscription.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.httpBody = body
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue("aes128gcm", forHTTPHeaderField: "Content-Encoding")
        request.setValue(String(max(0, ttl)), forHTTPHeaderField: "TTL")
        request.setValue(urgency(for: message.priority), forHTTPHeaderField: "Urgency")
        if let topic = topic(for: message.tag) {
            request.setValue(topic, forHTTPHeaderField: "Topic")
        }
        request.setValue(VAPID.authorization(token: token, key: vapidKey), forHTTPHeaderField: "Authorization")
        return request
    }
}

/// Lecture de la réponse du service push.
enum WebPushResponse: Equatable {
    case delivered
    /// 404 ou 410 : l'abonnement n'existe plus, il faut réappairer.
    case expired
    case rejected(Int, String?)

    static func outcome(status: Int, body: Data) -> WebPushResponse {
        switch status {
        case 200..<300: .delivered
        case 404, 410: .expired
        default: .rejected(status, reason(in: body))
        }
    }

    /// Apple répond `{"reason": "BadJwtToken"}` ; le motif ne contient rien de secret.
    private static func reason(in body: Data) -> String? {
        struct Body: Decodable { var reason: String? }
        guard let reason = (try? JSONDecoder().decode(Body.self, from: body))?.reason?.nonEmptyTrimmed else { return nil }
        let safe = String(String.UnicodeScalarView(reason.unicodeScalars.filter(Base64URL.isAlphabet).prefix(64)))
        return safe.isEmpty ? nil : safe
    }
}
