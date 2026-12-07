import Foundation
import Security

/// Nom d'un secret rangé dans le trousseau. Un domaine ajoute ses clés par extension dans son dossier.
struct SecretKey: RawRepresentable, Hashable, Sendable {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }

    static let hueApplicationKey = SecretKey(rawValue: "hue.applicationKey")
    static let hueClientKey = SecretKey(rawValue: "hue.clientKey")
    static let hueCertificateFingerprint = SecretKey(rawValue: "hue.certificateFingerprint")
    static let consoToken = SecretKey(rawValue: "energy.consoToken")
    static let ntfyTopic = SecretKey(rawValue: "ntfy.topic")
    static let guestWifiPassword = SecretKey(rawValue: "guest.wifiPassword")
    static let guestExitCode = SecretKey(rawValue: "guest.exitCode")
}

protocol SecretStore: Sendable {
    func string(for key: SecretKey) -> String?
    func set(_ value: String?, for key: SecretKey) throws
}

enum SecretStoreError: LocalizedError {
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .keychain(let status): "Le trousseau a refusé l'enregistrement (code \(status))."
        }
    }
}

struct KeychainStore: SecretStore {
    var service = "fr.piegelin.totem"

    func string(for key: SecretKey) -> String? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            if status != errSecItemNotFound {
                Log.storage.error("Lecture du trousseau en échec, clé \(key.rawValue, privacy: .public), code \(status)")
            }
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func set(_ value: String?, for key: SecretKey) throws {
        let query = baseQuery(for: key)
        guard let value, !value.isEmpty else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw SecretStoreError.keychain(status)
            }
            return
        }
        let data = Data(value.utf8)
        let update: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(insert as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw SecretStoreError.keychain(status) }
    }

    private func baseQuery(for key: SecretKey) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
        ]
    }
}

/// Pour les tests et la démo.
final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [SecretKey: String]

    init(_ values: [SecretKey: String] = [:]) {
        self.values = values
    }

    func string(for key: SecretKey) -> String? {
        lock.withLock { values[key] }
    }

    func set(_ value: String?, for key: SecretKey) throws {
        lock.withLock { values[key] = (value?.isEmpty ?? true) ? nil : value }
    }
}
