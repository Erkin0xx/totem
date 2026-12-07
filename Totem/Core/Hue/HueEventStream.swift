import Foundation

/// Message Server-Sent Events complet.
struct SSEMessage: Equatable, Sendable {
    var id: String?
    var event: String?
    var data: String
}

/// Parseur SSE incrémental. Les morceaux reçus du réseau coupent n'importe où, y compris au milieu
/// d'un caractère UTF-8 : on travaille sur les octets et on ne décode que des lignes complètes
/// (un retour à la ligne n'apparaît jamais à l'intérieur d'un caractère multi-octets).
struct HueSSEParser: Sendable {
    private var buffer: [UInt8] = []
    private var dataLines: [String] = []
    private var eventId: String?
    private var eventName: String?
    private var hasData = false
    /// Dernier octet lu était un CR : un LF qui suit immédiatement termine la même ligne.
    private var pendingCR = false

    /// Identifiant du dernier message reçu, à renvoyer en `Last-Event-ID` si besoin.
    private(set) var lastEventId: String?

    init() {}

    mutating func feed(_ text: String) -> [SSEMessage] {
        feed(Data(text.utf8))
    }

    mutating func feed(_ chunk: Data) -> [SSEMessage] {
        var messages: [SSEMessage] = []
        for byte in chunk {
            if pendingCR {
                pendingCR = false
                if byte == 0x0A { continue }
            }
            switch byte {
            case 0x0A:
                if let message = endLine() { messages.append(message) }
            case 0x0D:
                pendingCR = true
                if let message = endLine() { messages.append(message) }
            default:
                buffer.append(byte)
            }
        }
        return messages
    }

    private mutating func endLine() -> SSEMessage? {
        let line = String(decoding: buffer, as: UTF8.self)
        buffer.removeAll(keepingCapacity: true)
        if line.isEmpty { return dispatch() }
        if line.hasPrefix(":") { return nil }
        let field: Substring
        var value: Substring
        if let colon = line.firstIndex(of: ":") {
            field = line[..<colon]
            value = line[line.index(after: colon)...]
            if value.hasPrefix(" ") { value = value.dropFirst() }
        } else {
            field = Substring(line)
            value = ""
        }
        switch field {
        case "data":
            dataLines.append(String(value))
            hasData = true
        case "id":
            if !value.contains("\0") { eventId = String(value) }
        case "event":
            eventName = String(value)
        default:
            break
        }
        return nil
    }

    private mutating func dispatch() -> SSEMessage? {
        defer {
            dataLines.removeAll()
            eventName = nil
            hasData = false
        }
        if let eventId { lastEventId = eventId }
        guard hasData else { return nil }
        return SSEMessage(id: eventId, event: eventName, data: dataLines.joined(separator: "\n"))
    }
}

/// Conteneur d'événements du pont : `data:` porte un tableau de `{type, data: [ressources]}`.
struct HueEvent: Equatable, Sendable {
    enum Kind: String, Sendable {
        case add, update, delete, error
    }

    var kind: Kind
    var resources: [HueJSON]

    /// Décode le champ `data` d'un message SSE ; un conteneur illisible est ignoré.
    static func decode(_ data: String) -> [HueEvent] {
        guard let json = try? HueJSON.parse(data) else { return [] }
        let containers = json.array ?? [json]
        return containers.compactMap { container in
            guard let type = container["type"]?.string, let kind = Kind(rawValue: type) else { return nil }
            return HueEvent(kind: kind, resources: container["data"]?.array ?? [])
        }
    }
}
