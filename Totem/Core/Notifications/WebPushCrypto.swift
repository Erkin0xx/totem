import CryptoKit
import Foundation

/// Base64 « URL et nom de fichier » sans remplissage (RFC 4648 §5), le format des clés Web Push.
enum Base64URL {
    static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Nil si le texte contient autre chose que l'alphabet base64url (le remplissage final est toléré).
    static func decode(_ text: String) -> Data? {
        var body = Substring(text)
        while body.hasSuffix("=") { body.removeLast() }
        guard body.unicodeScalars.allSatisfy({ isAlphabet($0) }), body.count % 4 != 1 else { return nil }
        var standard = body.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        standard += String(repeating: "=", count: (4 - standard.count % 4) % 4)
        return Data(base64Encoded: standard)
    }

    static func isAlphabet(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "A"..."Z", "a"..."z", "0"..."9", "-", "_": true
        default: false
        }
    }
}

/// Chiffrement d'un message Web Push : RFC 8291 sur le codage `aes128gcm` de la RFC 8188, en un
/// seul enregistrement. Le sel et la clé éphémère sont injectables pour rejouer le vecteur de
/// l'annexe A de la RFC 8291.
enum WebPushEncryption {
    static let recordSize: UInt32 = 4096
    /// Sel (16) + taille d'enregistrement (4) + longueur de l'identifiant (1) + clé publique (65).
    static let headerLength = 86
    /// Un service push n'est tenu d'accepter que 4096 octets de corps (RFC 8030 §7.2).
    static let maxBodyLength = 4096
    /// En-tête, délimiteur de remplissage (1) et étiquette AES-GCM (16) retirés : 3993 octets.
    static let maxPlaintextLength = maxBodyLength - headerLength - 1 - 16

    enum Failure: Error, Equatable {
        case invalidSalt
        case invalidAuthSecret
        case invalidUserAgentKey
        case plaintextTooLong
    }

    struct Keys {
        var contentEncryptionKey: SymmetricKey
        var nonce: Data
    }

    static func encrypt(
        _ plaintext: Data,
        userAgentPublicKey: Data,
        authSecret: Data,
        salt: Data,
        ephemeralKey: P256.KeyAgreement.PrivateKey
    ) throws -> Data {
        guard plaintext.count <= maxPlaintextLength else { throw Failure.plaintextTooLong }
        let keys = try deriveKeys(userAgentPublicKey: userAgentPublicKey, authSecret: authSecret,
                                  salt: salt, ephemeralKey: ephemeralKey)
        var record = plaintext
        // Dernier (et seul) enregistrement : délimiteur 0x02, sans remplissage supplémentaire.
        record.append(0x02)
        let sealed = try AES.GCM.seal(record, using: keys.contentEncryptionKey, nonce: AES.GCM.Nonce(data: keys.nonce))

        var body = Data(capacity: headerLength + record.count + 16)
        body.append(salt)
        withUnsafeBytes(of: recordSize.bigEndian) { body.append(contentsOf: $0) }
        let serverPublicKey = ephemeralKey.publicKey.x963Representation
        body.append(UInt8(serverPublicKey.count))
        body.append(serverPublicKey)
        body.append(sealed.ciphertext)
        body.append(sealed.tag)
        return body
    }

    static func deriveKeys(
        userAgentPublicKey: Data,
        authSecret: Data,
        salt: Data,
        ephemeralKey: P256.KeyAgreement.PrivateKey
    ) throws -> Keys {
        guard salt.count == 16 else { throw Failure.invalidSalt }
        guard authSecret.count == 16 else { throw Failure.invalidAuthSecret }
        guard let userAgentKey = try? P256.KeyAgreement.PublicKey(x963Representation: userAgentPublicKey) else {
            throw Failure.invalidUserAgentKey
        }
        let ecdhSecret = try ephemeralKey.sharedSecretFromKeyAgreement(with: userAgentKey)

        var keyInfo = Data("WebPush: info".utf8)
        keyInfo.append(0)
        keyInfo.append(userAgentKey.x963Representation)
        keyInfo.append(ephemeralKey.publicKey.x963Representation)
        let ikm = ecdhSecret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: authSecret,
                                                     sharedInfo: keyInfo, outputByteCount: 32)

        let cek = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt,
                                         info: info("Content-Encoding: aes128gcm"), outputByteCount: 16)
        let nonce = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt,
                                           info: info("Content-Encoding: nonce"), outputByteCount: 12)
        return Keys(contentEncryptionKey: cek, nonce: nonce.withUnsafeBytes { Data($0) })
    }

    private static func info(_ label: String) -> Data {
        var data = Data(label.utf8)
        data.append(0)
        return data
    }

    static func randomSalt() -> Data {
        SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
    }
}

/// Authentification VAPID (RFC 8292) : un JWT ES256 signé par la clé privée de l'iPad.
enum VAPID {
    /// URL de la PWA plutôt qu'une adresse e-mail (décision 008).
    static let subject = "https://erkin0xx.github.io/totem/"
    /// La RFC autorise 24 h ; 12 h laisse de la marge aux horloges décalées.
    static let maxLifetime: TimeInterval = 12 * 3600

    enum Failure: Error, Equatable {
        case invalidEndpoint
    }

    /// Origine de l'adresse d'abonnement : `https://web.push.apple.com`, port gardé s'il n'est pas 443.
    static func audience(for endpoint: URL) -> String? {
        guard let components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(), !host.isEmpty else { return nil }
        let port = components.port.map { ($0 == 443 && scheme == "https") ? "" : ":\($0)" } ?? ""
        return "\(scheme)://\(host)\(port)"
    }

    static func token(
        endpoint: URL,
        key: P256.Signing.PrivateKey,
        now: Date,
        lifetime: TimeInterval = maxLifetime,
        subject: String = subject
    ) throws -> String {
        guard let audience = audience(for: endpoint) else { throw Failure.invalidEndpoint }
        struct Header: Encodable { let typ = "JWT"; let alg = "ES256" }
        struct Claims: Encodable { let aud: String; let exp: Int; let sub: String }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let expiry = Int(now.addingTimeInterval(min(lifetime, maxLifetime)).timeIntervalSince1970)
        let header = Base64URL.encode(try encoder.encode(Header()))
        let claims = Base64URL.encode(try encoder.encode(Claims(aud: audience, exp: expiry, sub: subject)))
        let signingInput = "\(header).\(claims)"
        // `rawRepresentation` donne r || s sur 64 octets, la forme exigée par JWS (RFC 7518 §3.4).
        let signature = try key.signature(for: Data(signingInput.utf8)).rawRepresentation
        return "\(signingInput).\(Base64URL.encode(signature))"
    }

    static func publicKey(of key: P256.Signing.PrivateKey) -> String {
        Base64URL.encode(key.publicKey.x963Representation)
    }

    static func authorization(token: String, key: P256.Signing.PrivateKey) -> String {
        "vapid t=\(token), k=\(publicKey(of: key))"
    }
}
