import Foundation

/// Petits fichiers JSON locaux (voir docs/decisions/001-stockage-local.md).
protocol LocalStore: Sendable {
    func load<Value: Decodable>(_ type: Value.Type, key: String) -> Value?
    func save<Value: Encodable>(_ value: Value, key: String) throws
    func remove(key: String)
    /// Un fichier existe pour cette clé, lisible ou non.
    func contains(key: String) -> Bool
    /// Déplace le fichier d'une clé sous une autre, par exemple pour garder de côté un fichier illisible.
    func move(key: String, to newKey: String) throws
}

extension LocalStore {
    func contains(key: String) -> Bool { false }
    func move(key: String, to newKey: String) throws {}
}

struct FileLocalStore: LocalStore {
    let directory: URL

    static func applicationSupport() -> FileLocalStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return FileLocalStore(directory: base.appending(path: "Totem", directoryHint: .isDirectory))
    }

    func load<Value: Decodable>(_ type: Value.Type, key: String) -> Value? {
        let url = fileURL(key)
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try JSONCoding.decoder.decode(Value.self, from: data)
        } catch {
            Log.storage.error("Fichier local illisible \(key, privacy: .public) : \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func save<Value: Encodable>(_ value: Value, key: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONCoding.encoder.encode(value)
        try data.write(to: fileURL(key), options: [.atomic])
    }

    func remove(key: String) {
        try? FileManager.default.removeItem(at: fileURL(key))
    }

    func contains(key: String) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(key).path)
    }

    func move(key: String, to newKey: String) throws {
        try FileManager.default.moveItem(at: fileURL(key), to: fileURL(newKey))
    }

    private func fileURL(_ key: String) -> URL {
        directory.appending(path: "\(key).json")
    }
}

final class InMemoryLocalStore: LocalStore, @unchecked Sendable {
    private let lock = NSLock()
    private var files: [String: Data] = [:]

    init() {}

    func load<Value: Decodable>(_ type: Value.Type, key: String) -> Value? {
        guard let data = lock.withLock({ files[key] }) else { return nil }
        return try? JSONCoding.decoder.decode(Value.self, from: data)
    }

    func save<Value: Encodable>(_ value: Value, key: String) throws {
        let data = try JSONCoding.encoder.encode(value)
        lock.withLock { files[key] = data }
    }

    func remove(key: String) {
        _ = lock.withLock { files.removeValue(forKey: key) }
    }

    func contains(key: String) -> Bool {
        lock.withLock { files[key] != nil }
    }

    func move(key: String, to newKey: String) throws {
        lock.withLock {
            files[newKey] = files.removeValue(forKey: key)
        }
    }
}

enum JSONCoding {
    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

extension KeyedDecodingContainer {
    /// Lecture tolérante : une clé absente ou illisible donne la valeur par défaut.
    /// Les réglages stockés survivent ainsi à l'ajout d'un champ.
    func value<Value: Decodable>(_ key: Key, default defaultValue: Value) -> Value {
        (try? decodeIfPresent(Value.self, forKey: key)).flatMap { $0 } ?? defaultValue
    }
}
