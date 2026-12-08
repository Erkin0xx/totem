import CryptoKit
import Foundation
import Testing
@testable import Totem

// MARK: Outils

/// Valeurs de l'annexe A de la RFC 8291.
enum RFC8291 {
    static let plaintext = "When I grow up, I want to be a watermelon"
    static let serverPrivateKey = "yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw"
    static let serverPublicKey = "BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8"
    static let userAgentPrivateKey = "q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94"
    static let userAgentPublicKey = "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4"
    static let salt = "DGv6ra1nlYgDCS1FRnbzlw"
    static let authSecret = "BTBZMqHH6r4Tts7J_aSIgg"
    static let contentEncryptionKey = "oIhVW04MRdy2XN9CiKLxTg"
    static let nonce = "4h_95klXJ5E_qnoN"
    static let body = "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27ml"
        + "mlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPT"
        + "pK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN"
}

func b64(_ text: String) -> Data {
    guard let data = Base64URL.decode(text) else { fatalError("base64url de test illisible : \(text)") }
    return data
}

/// iPhone simulé : sa paire de clés et son secret d'authentification, pour déchiffrer ce qu'il reçoit.
struct FakeUserAgent {
    var privateKey = P256.KeyAgreement.PrivateKey()
    var auth = Data((0..<16).map { UInt8($0 * 7 % 256) })

    func subscription(endpoint: String = "https://web.push.apple.com/QGuQyavXutnMIcsdTfP6TJ") -> PushSubscription {
        PushSubscription(endpoint: URL(string: endpoint)!, p256dh: privateKey.publicKey.x963Representation, auth: auth)
    }

    /// Déchiffrement selon la RFC 8291 et la RFC 8188, écrit sans passer par l'encodeur de Totem.
    func decrypt(_ body: Data) throws -> Data {
        let body = Data(body)
        let salt = body.subdata(in: 0..<16)
        let recordSize = body.subdata(in: 16..<20).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        #expect(recordSize == 4096)
        let idLength = Int(body[20])
        let serverKey = body.subdata(in: 21..<(21 + idLength))
        let sealed = body.subdata(in: (21 + idLength)..<body.count)

        let server = try P256.KeyAgreement.PublicKey(x963Representation: serverKey)
        let shared = try privateKey.sharedSecretFromKeyAgreement(with: server)
        let keyInfo = Data("WebPush: info".utf8) + [0] + privateKey.publicKey.x963Representation + serverKey
        let ikm = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: auth, sharedInfo: keyInfo, outputByteCount: 32)
        let cek = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt,
                                         info: Data("Content-Encoding: aes128gcm".utf8) + [0], outputByteCount: 16)
        let nonce = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt,
                                           info: Data("Content-Encoding: nonce".utf8) + [0], outputByteCount: 12)
        let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonce.withUnsafeBytes { Data($0) }),
                                        ciphertext: sealed.dropLast(16), tag: sealed.suffix(16))
        var record = try AES.GCM.open(box, using: cek)
        while record.last == 0 { record.removeLast() }
        #expect(record.last == 0x02)
        record.removeLast()
        return record
    }
}

final class PushRecordingTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [URLRequest] = []
    let status: Int
    let body: Data
    let failure: HTTPError?
    /// Appelé pendant l'attente de la réponse, pour simuler ce qui se passe entre-temps.
    let duringRequest: (@Sendable () async -> Void)?

    init(status: Int = 201, body: String = "", failure: HTTPError? = nil, duringRequest: (@Sendable () async -> Void)? = nil) {
        self.status = status
        self.body = Data(body.utf8)
        self.failure = failure
        self.duringRequest = duringRequest
    }

    var requests: [URLRequest] { lock.withLock { stored } }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { stored.append(request) }
        await duringRequest?()
        if let failure { throw failure }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (body, response)
    }
}

private func jsonObject(_ data: Data) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

// MARK: Chiffrement

struct WebPushEncryptionTests {
    @Test func base64URLRoundTripAndRejectsGarbage() {
        let data = Data([0xfb, 0xff, 0xfe, 0x00, 0x3e])
        #expect(Base64URL.encode(data) == "-__-AD4")
        #expect(Base64URL.decode("-__-AD4") == data)
        #expect(Base64URL.decode("-__-AD4=") == data)
        #expect(Base64URL.decode("+//+AD4") == nil)
        #expect(Base64URL.decode("a b") == nil)
        #expect(Base64URL.decode("abcde") == nil)
    }

    @Test func rfc8291AppendixAKeys() throws {
        let server = try P256.KeyAgreement.PrivateKey(rawRepresentation: b64(RFC8291.serverPrivateKey))
        #expect(server.publicKey.x963Representation == b64(RFC8291.serverPublicKey))
        let keys = try WebPushEncryption.deriveKeys(userAgentPublicKey: b64(RFC8291.userAgentPublicKey),
                                                    authSecret: b64(RFC8291.authSecret),
                                                    salt: b64(RFC8291.salt), ephemeralKey: server)
        #expect(keys.contentEncryptionKey.withUnsafeBytes { Data($0) } == b64(RFC8291.contentEncryptionKey))
        #expect(keys.nonce == b64(RFC8291.nonce))
    }

    @Test func rfc8291AppendixAIsReproducedByteForByte() throws {
        let server = try P256.KeyAgreement.PrivateKey(rawRepresentation: b64(RFC8291.serverPrivateKey))
        let body = try WebPushEncryption.encrypt(Data(RFC8291.plaintext.utf8),
                                                 userAgentPublicKey: b64(RFC8291.userAgentPublicKey),
                                                 authSecret: b64(RFC8291.authSecret),
                                                 salt: b64(RFC8291.salt), ephemeralKey: server)
        #expect(body == b64(RFC8291.body))
        #expect(Base64URL.encode(body) == RFC8291.body)
    }

    @Test func rfc8291VectorDecryptsWithTheUserAgentKey() throws {
        let agent = FakeUserAgent(privateKey: try P256.KeyAgreement.PrivateKey(rawRepresentation: b64(RFC8291.userAgentPrivateKey)),
                                  auth: b64(RFC8291.authSecret))
        #expect(String(decoding: try agent.decrypt(b64(RFC8291.body)), as: UTF8.self) == RFC8291.plaintext)
    }

    @Test func roundTripWithRandomKeys() throws {
        let agent = FakeUserAgent()
        let plaintext = Data("Lampes oubliées : Salon, Entrée".utf8)
        let body = try WebPushEncryption.encrypt(plaintext, userAgentPublicKey: agent.subscription().p256dh,
                                                 authSecret: agent.auth, salt: WebPushEncryption.randomSalt(),
                                                 ephemeralKey: P256.KeyAgreement.PrivateKey())
        #expect(body.count == WebPushEncryption.headerLength + plaintext.count + 1 + 16)
        #expect(try agent.decrypt(body) == plaintext)
    }

    @Test func refusesBadInputs() {
        let agent = FakeUserAgent()
        let key = P256.KeyAgreement.PrivateKey()
        let salt = WebPushEncryption.randomSalt()
        #expect(throws: WebPushEncryption.Failure.invalidSalt) {
            try WebPushEncryption.encrypt(Data("x".utf8), userAgentPublicKey: agent.subscription().p256dh,
                                          authSecret: agent.auth, salt: Data(count: 8), ephemeralKey: key)
        }
        #expect(throws: WebPushEncryption.Failure.invalidAuthSecret) {
            try WebPushEncryption.encrypt(Data("x".utf8), userAgentPublicKey: agent.subscription().p256dh,
                                          authSecret: Data(count: 4), salt: salt, ephemeralKey: key)
        }
        #expect(throws: WebPushEncryption.Failure.invalidUserAgentKey) {
            try WebPushEncryption.encrypt(Data("x".utf8), userAgentPublicKey: Data(count: 65),
                                          authSecret: agent.auth, salt: salt, ephemeralKey: key)
        }
        #expect(throws: WebPushEncryption.Failure.plaintextTooLong) {
            try WebPushEncryption.encrypt(Data(count: 3994), userAgentPublicKey: agent.subscription().p256dh,
                                          authSecret: agent.auth, salt: salt, ephemeralKey: key)
        }
    }
}

// MARK: VAPID

struct VAPIDTests {
    let now = iso("2026-12-08T10:00:00+01:00")

    @Test func audienceIsTheEndpointOrigin() {
        #expect(VAPID.audience(for: URL(string: "https://web.push.apple.com/QGuQyavXutnMIcsdTfP6TJ")!) == "https://web.push.apple.com")
        #expect(VAPID.audience(for: URL(string: "https://Push.Example.net:443/a")!) == "https://push.example.net")
        #expect(VAPID.audience(for: URL(string: "https://push.example.net:8443/a/b?c")!) == "https://push.example.net:8443")
    }

    @Test func tokenIsASignedES256JWT() throws {
        let key = P256.Signing.PrivateKey()
        let token = try VAPID.token(endpoint: URL(string: "https://web.push.apple.com/abc")!, key: key, now: now)
        let parts = token.split(separator: ".").map(String.init)
        try #require(parts.count == 3)

        let header = try jsonObject(b64(parts[0]))
        #expect(header["alg"] as? String == "ES256")
        #expect(header["typ"] as? String == "JWT")

        let claims = try jsonObject(b64(parts[1]))
        #expect(claims["aud"] as? String == "https://web.push.apple.com")
        #expect(claims["sub"] as? String == "https://erkin0xx.github.io/totem/")
        #expect(claims["exp"] as? Int == Int(now.timeIntervalSince1970) + 12 * 3600)

        let signature = try P256.Signing.ECDSASignature(rawRepresentation: b64(parts[2]))
        #expect(b64(parts[2]).count == 64)
        #expect(key.publicKey.isValidSignature(signature, for: Data("\(parts[0]).\(parts[1])".utf8)))
        #expect(!P256.Signing.PrivateKey().publicKey.isValidSignature(signature, for: Data("\(parts[0]).\(parts[1])".utf8)))
    }

    @Test func lifetimeNeverExceedsTwelveHours() throws {
        let token = try VAPID.token(endpoint: URL(string: "https://web.push.apple.com/abc")!,
                                    key: P256.Signing.PrivateKey(), now: now, lifetime: 48 * 3600)
        let claims = try jsonObject(b64(String(token.split(separator: ".")[1])))
        #expect(claims["exp"] as? Int == Int(now.timeIntervalSince1970) + 12 * 3600)
    }

    @Test func authorizationCarriesTokenAndPublicKey() {
        let key = P256.Signing.PrivateKey()
        let header = VAPID.authorization(token: "a.b.c", key: key)
        #expect(header == "vapid t=a.b.c, k=\(Base64URL.encode(key.publicKey.x963Representation))")
        #expect(VAPID.publicKey(of: key).count == 87)
    }
}

// MARK: Requête

struct WebPushRequestTests {
    let now = iso("2026-12-08T10:00:00+01:00")
    let agent = FakeUserAgent()
    let vapid = P256.Signing.PrivateKey()

    func forgottenLights() -> PushMessage {
        PushMessage(title: "Lampes oubliées", body: "1 lampe est restée allumée.\nSalon : Lampadaire", priority: .high,
                    actions: [PushAction(label: "Éteindre", url: URL(string: "shortcuts://run-shortcut?name=Totem%20%C3%89teindre")!, kind: .allOff)],
                    tag: "lampes-oubliees")
    }

    @Test func buildsAnEncryptedSignedRequest() throws {
        let request = try WebPushRequestBuilder.request(for: forgottenLights(), subscription: agent.subscription(),
                                                        vapidKey: vapid, now: now)
        #expect(request.httpMethod == "POST")
        #expect(request.url == agent.subscription().endpoint)
        #expect(request.value(forHTTPHeaderField: "Content-Encoding") == "aes128gcm")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/octet-stream")
        #expect(request.value(forHTTPHeaderField: "TTL") == "43200")
        #expect(request.value(forHTTPHeaderField: "Urgency") == "high")
        #expect(request.value(forHTTPHeaderField: "Topic") == "lampes-oubliees")
        let authorization = try #require(request.value(forHTTPHeaderField: "Authorization"))
        #expect(authorization.hasPrefix("vapid t="))
        #expect(authorization.hasSuffix(", k=\(VAPID.publicKey(of: vapid))"))

        let payload = try jsonObject(try agent.decrypt(try #require(request.httpBody)))
        #expect(payload["title"] as? String == "Lampes oubliées")
        #expect(payload["body"] as? String == "1 lampe est restée allumée.\nSalon : Lampadaire")
        #expect(payload["tag"] as? String == "lampes-oubliees")
        #expect(payload["url"] == nil)
        let actions = try #require(payload["actions"] as? [[String: Any]])
        #expect(actions.count == 1)
        #expect(actions[0]["label"] as? String == "Éteindre")
        #expect(actions[0]["url"] as? String == "shortcuts://run-shortcut?name=Totem%20%C3%89teindre")
        #expect(actions[0]["kind"] as? String == "all-off")
    }

    @Test func injectedSaltAndKeyMakeTheBodyDeterministic() throws {
        let salt = b64(RFC8291.salt)
        let ephemeral = try P256.KeyAgreement.PrivateKey(rawRepresentation: b64(RFC8291.serverPrivateKey))
        let first = try WebPushRequestBuilder.request(for: forgottenLights(), subscription: agent.subscription(), vapidKey: vapid,
                                                      now: now, salt: salt, ephemeralKey: ephemeral)
        let second = try WebPushRequestBuilder.request(for: forgottenLights(), subscription: agent.subscription(), vapidKey: vapid,
                                                       now: now, salt: salt, ephemeralKey: ephemeral)
        #expect(first.httpBody == second.httpBody)
        #expect(first.httpBody?.prefix(16) == salt)
    }

    @Test func optionalFieldsAndUrgency() throws {
        let message = PushMessage(title: "Trajet", body: "Touche pour lancer Waze.", priority: .min,
                                  click: URL(string: "https://waze.com/ul?ll=1,2&navigate=yes"))
        let request = try WebPushRequestBuilder.request(for: message, subscription: agent.subscription(), vapidKey: vapid, now: now)
        #expect(request.value(forHTTPHeaderField: "Urgency") == "very-low")
        #expect(request.value(forHTTPHeaderField: "Topic") == nil)
        let payload = try jsonObject(try agent.decrypt(try #require(request.httpBody)))
        #expect(payload["url"] as? String == "https://waze.com/ul?ll=1,2&navigate=yes")
        #expect((payload["actions"] as? [Any])?.isEmpty == true)

        #expect(WebPushRequestBuilder.urgency(for: .low) == "low")
        #expect(WebPushRequestBuilder.urgency(for: .normal) == "normal")
        #expect(WebPushRequestBuilder.urgency(for: .urgent) == "high")
    }

    @Test func topicMustBeShortURLSafeBase64() {
        #expect(WebPushRequestBuilder.topic(for: "charge-ipad") == "charge-ipad")
        #expect(WebPushRequestBuilder.topic(for: "lampes oubliées") == nil)
        #expect(WebPushRequestBuilder.topic(for: String(repeating: "a", count: 33)) == nil)
        #expect(WebPushRequestBuilder.topic(for: nil) == nil)
    }

    @Test func httpEndpointIsRefused() {
        let insecure = agent.subscription(endpoint: "http://web.push.apple.com/abc")
        #expect(throws: WebPushError.insecureEndpoint) {
            try WebPushRequestBuilder.request(for: forgottenLights(), subscription: insecure, vapidKey: vapid, now: now)
        }
    }

    @Test func unknownPushServiceIsRefused() {
        let foreign = agent.subscription(endpoint: "https://collecte.example.net/push")
        #expect(throws: WebPushError.unknownPushService("collecte.example.net")) {
            try WebPushRequestBuilder.request(for: forgottenLights(), subscription: foreign, vapidKey: vapid, now: now)
        }
    }

    @Test func longBodyIsTruncatedUnderFourKilobytes() throws {
        for filler in ["é", "\"\n", "a", "🙂"] {
            let message = PushMessage(title: "Pense-bête", body: String(repeating: filler, count: 5_000))
            let request = try WebPushRequestBuilder.request(for: message, subscription: agent.subscription(), vapidKey: vapid, now: now)
            let body = try #require(request.httpBody)
            #expect(body.count <= 4096)
            let payload = try jsonObject(try agent.decrypt(body))
            #expect(payload["title"] as? String == "Pense-bête")
            let text = try #require(payload["body"] as? String)
            #expect(text.hasSuffix("\u{2026}"))
            #expect(text.count > 500)
        }
    }

    @Test func hugeTitleIsTruncatedOnceTheBodyIsGone() throws {
        let data = try WebPushPayload.encode(PushMessage(title: String(repeating: "t", count: 6_000), body: "corps"))
        #expect(data.count <= WebPushEncryption.maxPlaintextLength)
        let payload = try jsonObject(data)
        #expect(payload["body"] as? String == "")
        #expect((payload["title"] as? String)?.hasSuffix("\u{2026}") == true)
    }

    @Test func shortBodyIsKeptWhole() throws {
        let data = try WebPushPayload.encode(PushMessage(title: "T", body: "Court"))
        #expect(try jsonObject(data)["body"] as? String == "Court")
    }
}

// MARK: Appairage

struct PushPairingTests {
    let agent = FakeUserAgent()
    let serverKey = VAPID.publicKey(of: P256.Signing.PrivateKey())

    func encoded(_ json: String) -> String {
        "totem-push:v1:" + Base64URL.encode(Data(json.utf8))
    }

    @Test func parsesTheTextProducedByThePWA() throws {
        let subscription = agent.subscription()
        let text = PushPairing.text(for: subscription, serverKey: serverKey)
        #expect(text.hasPrefix("totem-push:v1:"))
        #expect(try PushPairing.parse(text, serverKey: serverKey) == subscription)
        // Copie coupée en plusieurs lignes ou entourée d'espaces.
        let wrapped = "  " + text.enumerated().map { $0.offset % 40 == 39 ? "\($0.element)\n" : "\($0.element)" }.joined() + "\n"
        #expect(try PushPairing.parse(wrapped, serverKey: serverKey) == subscription)
        // Champs en plus du navigateur ignorés.
        let json = #"{"endpoint":"https://web.push.apple.com/abc","keys":{"p256dh":"\#(Base64URL.encode(subscription.p256dh))","auth":"\#(Base64URL.encode(subscription.auth))"},"expirationTime":null,"k":"\#(serverKey)"}"#
        #expect(try PushPairing.parse(encoded(json), serverKey: serverKey).endpoint.absoluteString == "https://web.push.apple.com/abc")
    }

    @Test func serverKeyIsRequiredInVersionOne() {
        let p256dh = Base64URL.encode(agent.subscription().p256dh)
        let auth = Base64URL.encode(agent.auth)
        let withoutKey = encoded(#"{"endpoint":"https://web.push.apple.com/a","keys":{"p256dh":"\#(p256dh)","auth":"\#(auth)"}}"#)
        #expect(throws: PushPairing.Failure.missingField("k")) { try PushPairing.parse(withoutKey, serverKey: serverKey) }
        #expect(throws: PushPairing.Failure.missingField("k")) { try PushPairing.parse(withoutKey) }
        let emptyKey = encoded(#"{"endpoint":"https://web.push.apple.com/a","keys":{"p256dh":"\#(p256dh)","auth":"\#(auth)"},"k":" "}"#)
        #expect(throws: PushPairing.Failure.missingField("k")) { try PushPairing.parse(emptyKey, serverKey: serverKey) }
    }

    /// Texte produit par `pairingText` de pwa/lib.js (même valeur dans pwa/tests/lib.test.mjs).
    @Test func parsesTheTextOfThePWAScript() throws {
        let text = "totem-push:v1:eyJlbmRwb2ludCI6Imh0dHBzOi8vd2ViLnB1c2guYXBwbGUuY29tL1FHdVF5YXZYdXRuTUljc2RUZlA2VEoiLCJrZXlzIjp7InAyNTZkaCI6IkJDVnhzcjdOX2VOZ1ZScXZIdEQwelRac0VjNi1WVi1KdkxleGhxVXpPUmN4YU96aTYtQVlXWHZUQkhtNGJqeVBqczdWZDhwWkdINlNScGtOdG9JQWl3NCIsImF1dGgiOiJCVEJaTXFISDZyNFR0czdKX2FTSWdnIn0sImsiOiJCUDR6OUtzTjZuR1JUYlZZSV9jN1ZKU1BRVEJ0a2djeTI3bWxtbE1vWklJZ0RsbDZlM3ZDWUxvY0lubVlXQW1TNlRsekFDOHdFcUtLNlBCcnUzamw3QTgifQ"
        let subscription = try PushPairing.parse(text, serverKey: RFC8291.serverPublicKey)
        #expect(subscription.endpoint.absoluteString == "https://web.push.apple.com/QGuQyavXutnMIcsdTfP6TJ")
        #expect(subscription.p256dh == b64(RFC8291.userAgentPublicKey))
        #expect(subscription.auth == b64(RFC8291.authSecret))
    }

    @Test func rejectsAWrongPrefixOrVersion() {
        #expect(throws: PushPairing.Failure.empty) { try PushPairing.parse("  \n") }
        #expect(throws: PushPairing.Failure.wrongPrefix) { try PushPairing.parse("bonjour") }
        #expect(throws: PushPairing.Failure.wrongPrefix) { try PushPairing.parse("totem-push") }
        #expect(throws: PushPairing.Failure.unsupportedVersion("v2")) { try PushPairing.parse("totem-push:v2:abc") }
    }

    @Test func rejectsBrokenBase64OrJSON() {
        #expect(throws: PushPairing.Failure.invalidEncoding) { try PushPairing.parse("totem-push:v1:@@@") }
        #expect(throws: PushPairing.Failure.invalidEncoding) { try PushPairing.parse("totem-push:v1:abcde") }
        #expect(throws: PushPairing.Failure.invalidJSON) { try PushPairing.parse(encoded("pas du json")) }
    }

    @Test func rejectsMissingFields() {
        let p256dh = Base64URL.encode(agent.subscription().p256dh)
        let auth = Base64URL.encode(agent.auth)
        #expect(throws: PushPairing.Failure.missingField("endpoint")) {
            try PushPairing.parse(encoded(#"{"keys":{"p256dh":"\#(p256dh)","auth":"\#(auth)"}}"#))
        }
        #expect(throws: PushPairing.Failure.missingField("keys.p256dh")) {
            try PushPairing.parse(encoded(#"{"endpoint":"https://web.push.apple.com/a","keys":{"auth":"\#(auth)"}}"#))
        }
        #expect(throws: PushPairing.Failure.missingField("keys.auth")) {
            try PushPairing.parse(encoded(#"{"endpoint":"https://web.push.apple.com/a","keys":{"p256dh":"\#(p256dh)"}}"#))
        }
        #expect(throws: PushPairing.Failure.missingField("keys.p256dh")) {
            try PushPairing.parse(encoded(#"{"endpoint":"https://web.push.apple.com/a"}"#))
        }
    }

    func pairing(endpoint: String, p256dh: String? = nil, auth: String? = nil) -> String {
        let p256dh = p256dh ?? Base64URL.encode(agent.subscription().p256dh)
        let auth = auth ?? Base64URL.encode(agent.auth)
        return encoded(#"{"endpoint":"\#(endpoint)","keys":{"p256dh":"\#(p256dh)","auth":"\#(auth)"},"k":"\#(serverKey)"}"#)
    }

    @Test func rejectsInsecureEndpointsAndBadKeys() {
        #expect(throws: PushPairing.Failure.insecureEndpoint) {
            try PushPairing.parse(pairing(endpoint: "http://web.push.apple.com/a"), serverKey: serverKey)
        }
        #expect(throws: PushPairing.Failure.insecureEndpoint) {
            try PushPairing.parse(pairing(endpoint: "https://web.push.apple.com:8443/a"), serverKey: serverKey)
        }
        #expect(throws: PushPairing.Failure.insecureEndpoint) {
            try PushPairing.parse(pairing(endpoint: "https://moi@web.push.apple.com/a"), serverKey: serverKey)
        }
        #expect(throws: PushPairing.Failure.invalidKey("p256dh")) {
            try PushPairing.parse(pairing(endpoint: "https://web.push.apple.com/a", p256dh: "AAAA"), serverKey: serverKey)
        }
        #expect(throws: PushPairing.Failure.invalidKey("auth")) {
            try PushPairing.parse(pairing(endpoint: "https://web.push.apple.com/a", auth: "AAAA"), serverKey: serverKey)
        }
    }

    @Test func acceptsOnlyKnownPushServices() throws {
        for endpoint in ["https://web.push.apple.com/a", "https://api.push.apple.com/a", "https://Web.Push.Apple.com:443/a",
                         "https://fcm.googleapis.com/fcm/send/abc", "https://updates.push.services.mozilla.com/wpush/v2/abc"] {
            #expect(try PushPairing.parse(pairing(endpoint: endpoint), serverKey: serverKey).endpoint.absoluteString == endpoint)
        }
        let refused = [
            ("https://push.example.net/a", "push.example.net"),
            ("https://push.apple.com/a", "push.apple.com"),
            ("https://evilpush.apple.com/a", "evilpush.apple.com"),
            ("https://web.push.apple.com.example.net/a", "web.push.apple.com.example.net"),
            ("https://fcm.googleapis.com.example.net/a", "fcm.googleapis.com.example.net"),
            ("https://other.googleapis.com/a", "other.googleapis.com"),
            ("https://192.168.1.10/a", "192.168.1.10"),
        ]
        for (endpoint, host) in refused {
            #expect(throws: PushPairing.Failure.unknownPushService(host)) {
                try PushPairing.parse(pairing(endpoint: endpoint), serverKey: serverKey)
            }
        }
        #expect(PushPairing.Failure.unknownPushService("push.example.net").localizedDescription.contains("push.example.net"))
    }

    @Test func rejectsASubscriptionMadeWithAnotherServerKey() {
        let text = PushPairing.text(for: agent.subscription(), serverKey: VAPID.publicKey(of: P256.Signing.PrivateKey()))
        #expect(throws: PushPairing.Failure.serverKeyMismatch) { try PushPairing.parse(text, serverKey: serverKey) }
    }

    @Test func errorsAreReadableInFrench() {
        #expect(PushPairing.Failure.wrongPrefix.localizedDescription.contains("totem-push:v1:"))
        #expect(PushPairing.Failure.missingField("endpoint").localizedDescription.contains("endpoint"))
    }
}

// MARK: Trousseau et réglages

struct WebPushKeyStoreTests {
    @Test func vapidKeyIsCreatedOnceThenReused() throws {
        let secrets = InMemorySecretStore()
        let keys = WebPushKeyStore(secrets: secrets)
        #expect(keys.vapidKey() == nil)
        let first = try keys.ensureVAPIDKey()
        let second = try keys.ensureVAPIDKey()
        #expect(first.rawRepresentation == second.rawRepresentation)
        #expect(keys.publicKey() == VAPID.publicKey(of: first))
        #expect(secrets.string(for: .webPushVAPIDPrivateKey) == Base64URL.encode(first.rawRepresentation))
    }

    @Test func regeneratingForgetsThePairing() throws {
        let keys = WebPushKeyStore(secrets: InMemorySecretStore())
        let old = try keys.ensureVAPIDKey()
        try keys.pair(FakeUserAgent().subscription(), at: iso("2026-12-08T10:00:00+01:00"))
        #expect(keys.subscription() != nil)
        let new = try keys.regenerateVAPIDKey()
        #expect(new.rawRepresentation != old.rawRepresentation)
        #expect(keys.subscription() == nil)
    }

    @Test func expiryIsPersisted() throws {
        let keys = WebPushKeyStore(secrets: InMemorySecretStore())
        let subscription = FakeUserAgent().subscription()
        try keys.pair(subscription, at: iso("2026-12-08T10:00:00+01:00"))
        #expect(try keys.markExpired(endpoint: subscription.endpoint, at: iso("2026-12-09T10:00:00+01:00")))
        let stored = try #require(keys.subscription())
        #expect(stored.subscription == subscription)
        #expect(stored.expiredAt == iso("2026-12-09T10:00:00+01:00"))
    }

    @Test func expiryOfAnotherEndpointLeavesThePairingAlone() throws {
        let keys = WebPushKeyStore(secrets: InMemorySecretStore())
        let current = FakeUserAgent().subscription(endpoint: "https://web.push.apple.com/nouveau")
        try keys.pair(current, at: iso("2026-12-08T10:00:00+01:00"))
        #expect(try !keys.markExpired(endpoint: URL(string: "https://web.push.apple.com/ancien")!, at: iso("2026-12-09T10:00:00+01:00")))
        #expect(keys.subscription()?.expiredAt == nil)
    }

    @Test func pairingLinkCarriesThePublicKeyInTheFragment() {
        let url = PushPairingLink.url(publicKey: "BPub-key_1")
        #expect(url.absoluteString == "https://erkin0xx.github.io/totem/#k=BPub-key_1")
        #expect(url.fragment == "k=BPub-key_1")
    }
}

struct NotificationSettingsTests {
    @Test func channelDefaultsToPWAAndDecodesTolerantly() throws {
        #expect(TotemSettings().notifications.channel == .pwa)
        let decoder = JSONDecoder()
        #expect(try decoder.decode(TotemSettings.self, from: Data("{}".utf8)).notifications.channel == .pwa)
        #expect(try decoder.decode(TotemSettings.self, from: Data(#"{"notifications":{"channel":"ntfy"}}"#.utf8)).notifications.channel == .ntfy)
        #expect(try decoder.decode(TotemSettings.self, from: Data(#"{"notifications":{"channel":"pigeon"}}"#.utf8)).notifications.channel == .pwa)
        #expect(try decoder.decode(TotemSettings.self, from: Data(#"{"notifications":42}"#.utf8)).notifications.channel == .pwa)
    }

    @MainActor
    @Test func factoryBuildsTheChosenChannel() {
        let environment = ServiceEnvironment(clock: TestClock(iso("2026-12-08T10:00:00+01:00")), time: .paris,
                                             secrets: InMemorySecretStore(), store: InMemoryLocalStore(),
                                             http: PushRecordingTransport(), defaultMode: .demo)
        let settings = SettingsStore(store: environment.store)
        #expect(NotificationServicesFactory.makeNotifier(mode: .live, environment: environment, settings: settings) is LiveWebPushNotifier)
        settings.value.notifications.channel = .ntfy
        #expect(NotificationServicesFactory.makeNotifier(mode: .live, environment: environment, settings: settings) is LiveNtfyNotifier)
        #expect(NotificationServicesFactory.makeNotifier(mode: .demo, environment: environment, settings: settings) is DemoNotifierService)
    }

    @MainActor
    @Test func rebuildingTheNotifierFollowsTheChannel() {
        let environment = ServiceEnvironment(clock: TestClock(iso("2026-12-08T10:00:00+01:00")), time: .paris,
                                             secrets: InMemorySecretStore(), store: InMemoryLocalStore(),
                                             http: PushRecordingTransport(), defaultMode: .demo)
        let services = AppServices(environment: environment)
        services.settings.value.demo.modes[ServiceDomain.notifications.rawValue] = .live
        services.rebuildNotifier()
        #expect(services.notifier is LiveWebPushNotifier)
        services.settings.value.notifications.channel = .ntfy
        services.rebuildNotifier()
        #expect(services.notifier is LiveNtfyNotifier)
    }
}

// MARK: Notifier

@MainActor
struct LiveWebPushNotifierTests {
    let clock = TestClock(iso("2026-12-08T10:00:00+01:00"))
    let agent = FakeUserAgent()

    func pairedSecrets() throws -> InMemorySecretStore {
        let secrets = InMemorySecretStore()
        let keys = WebPushKeyStore(secrets: secrets)
        try keys.ensureVAPIDKey()
        try keys.pair(agent.subscription(), at: clock.now)
        return secrets
    }

    let message = PushMessage(title: "Minuteur terminé", body: "Riz : c'est prêt.")

    @Test func notPairedSendsNothing() async throws {
        let transport = PushRecordingTransport()
        let notifier = LiveWebPushNotifier(secrets: InMemorySecretStore(), http: transport, clock: clock)
        #expect(notifier.health == .notConfigured(LiveWebPushNotifier.notPairedMessage))
        #expect(!notifier.isConfigured)
        await #expect(throws: WebPushError.notPaired) { try await notifier.send(message) }
        #expect(transport.requests.isEmpty)
    }

    @Test func createdIsDelivered() async throws {
        let transport = PushRecordingTransport(status: 201)
        let notifier = LiveWebPushNotifier(secrets: try pairedSecrets(), http: transport, clock: clock)
        #expect(notifier.health == .ok)
        try await notifier.send(message)
        #expect(transport.requests.count == 1)
        #expect(transport.requests[0].url == agent.subscription().endpoint)
        let payload = try jsonObject(try agent.decrypt(try #require(transport.requests[0].httpBody)))
        #expect(payload["title"] as? String == "Minuteur terminé")
        #expect(notifier.recentMessages.first == message)
        #expect(notifier.health == .ok)
    }

    @Test(arguments: [404, 410])
    func goneMarksTheSubscriptionExpired(status: Int) async throws {
        let secrets = try pairedSecrets()
        let transport = PushRecordingTransport(status: status)
        let notifier = LiveWebPushNotifier(secrets: secrets, http: transport, clock: clock)
        await #expect(throws: WebPushError.expired) { try await notifier.send(message) }
        #expect(notifier.health == .notConfigured(WebPushError.expired.localizedDescription))
        #expect(notifier.recentMessages.isEmpty)
        #expect(WebPushKeyStore(secrets: secrets).subscription()?.expiredAt == clock.now)

        await #expect(throws: WebPushError.expired) { try await notifier.send(message) }
        #expect(transport.requests.count == 1)

        let restarted = LiveWebPushNotifier(secrets: secrets, http: transport, clock: clock)
        #expect(restarted.health == .notConfigured(WebPushError.expired.localizedDescription))
        #expect(!restarted.isConfigured)
    }

    /// Un 410 visant l'ancien abonnement arrive après un réappairage fait pendant l'envoi.
    @Test func lateGoneForAnOldEndpointKeepsTheNewPairing() async throws {
        let secrets = try pairedSecrets()
        let fresh = FakeUserAgent().subscription(endpoint: "https://web.push.apple.com/nouvel-abonnement")
        let clock = clock
        let transport = PushRecordingTransport(status: 410) {
            try? WebPushKeyStore(secrets: secrets).pair(fresh, at: clock.now)
        }
        let notifier = LiveWebPushNotifier(secrets: secrets, http: transport, clock: clock)
        await #expect(throws: WebPushError.expired) { try await notifier.send(message) }

        let stored = try #require(WebPushKeyStore(secrets: secrets).subscription())
        #expect(stored.subscription == fresh)
        #expect(stored.expiredAt == nil)
        #expect(notifier.isConfigured)
        #expect(notifier.health == .ok)

        // Le notifier repart sur le nouvel abonnement.
        try await LiveWebPushNotifier(secrets: secrets, http: PushRecordingTransport(status: 201), clock: clock).send(message)
    }

    @Test func rejectedSignatureDegradesWithAppleReason() async throws {
        let transport = PushRecordingTransport(status: 403, body: #"{"reason":"BadJwtToken"}"#)
        let notifier = LiveWebPushNotifier(secrets: try pairedSecrets(), http: transport, clock: clock)
        await #expect(throws: WebPushError.rejected(403, "BadJwtToken")) { try await notifier.send(message) }
        guard case .degraded(let text) = notifier.health else {
            Issue.record("santé attendue : degraded")
            return
        }
        #expect(text.contains("403, BadJwtToken"))
        #expect(text.contains("régénère les clés"))
    }

    @Test(arguments: [(413, "trop gros"), (429, "patienter"), (500, "500")])
    func otherErrorsDegrade(status: Int, hint: String) async throws {
        let notifier = LiveWebPushNotifier(secrets: try pairedSecrets(), http: PushRecordingTransport(status: status), clock: clock)
        await #expect(throws: WebPushError.rejected(status, nil)) { try await notifier.send(message) }
        guard case .degraded(let text) = notifier.health else {
            Issue.record("santé attendue : degraded")
            return
        }
        #expect(text.contains(hint))
        #expect(notifier.recentMessages.isEmpty)
    }

    @Test func networkFailureDegrades() async throws {
        let notifier = LiveWebPushNotifier(secrets: try pairedSecrets(), http: PushRecordingTransport(failure: .offline), clock: clock)
        await #expect(throws: HTTPError.offline) { try await notifier.send(message) }
        if case .degraded = notifier.health {} else { Issue.record("santé attendue : degraded") }
    }

    @Test func pairingAfterLaunchIsPickedUpOnReload() async throws {
        let secrets = InMemorySecretStore()
        let notifier = LiveWebPushNotifier(secrets: secrets, http: PushRecordingTransport(), clock: clock)
        #expect(!notifier.isConfigured)
        let keys = WebPushKeyStore(secrets: secrets)
        try keys.ensureVAPIDKey()
        try keys.pair(agent.subscription(), at: clock.now)
        notifier.reloadConfiguration()
        #expect(notifier.isConfigured)
        #expect(notifier.health == .ok)
    }

    @Test func responseMapping() {
        #expect(WebPushResponse.outcome(status: 201, body: Data()) == .delivered)
        #expect(WebPushResponse.outcome(status: 200, body: Data()) == .delivered)
        #expect(WebPushResponse.outcome(status: 410, body: Data()) == .expired)
        #expect(WebPushResponse.outcome(status: 404, body: Data()) == .expired)
        #expect(WebPushResponse.outcome(status: 400, body: Data(#"{"reason":"BadExpirationDate"}"#.utf8)) == .rejected(400, "BadExpirationDate"))
        #expect(WebPushResponse.outcome(status: 403, body: Data("<html>".utf8)) == .rejected(403, nil))
    }
}
