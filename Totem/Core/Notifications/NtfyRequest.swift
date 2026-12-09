import Foundation

/// Sujet ntfy : il fait office de mot de passe (quiconque le connaît lit et publie), d'où le
/// trousseau et un sujet long et aléatoire.
enum NtfyTopic {
    /// Caractères acceptés par ntfy.sh : lettres ASCII, chiffres, tiret et soulignement, 64 au plus.
    static func isValid(_ topic: String) -> Bool {
        guard (1...64).contains(topic.count) else { return false }
        return topic.unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_")
        }
    }

    /// En dessous, un sujet se devine trop facilement.
    static let recommendedMinimumLength = 20

    static func isWeak(_ topic: String) -> Bool {
        topic.count < recommendedMinimumLength
    }

    static func generate<Generator: RandomNumberGenerator>(using generator: inout Generator) -> String {
        let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")
        let suffix = (0..<24).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &generator)] }
        return "totem-" + String(suffix)
    }

    static func generate() -> String {
        var generator = SystemRandomNumberGenerator()
        return generate(using: &generator)
    }
}

enum NtfyError: LocalizedError, Equatable {
    case notConfigured
    case invalidTopic

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Sujet ntfy non configuré : Réglages, iPhone, Notifications."
        case .invalidTopic: "Sujet ntfy invalide : lettres, chiffres, tiret et soulignement seulement, 64 caractères au plus."
        }
    }
}

/// Construction de la requête de publication.
///
/// Publication en JSON sur la racine du serveur plutôt qu'en en-têtes sur `/<sujet>` : les
/// en-têtes HTTP n'acceptent proprement que l'ASCII (les accents de « Éteindre » ou « Lampes
/// oubliées » demanderaient un encodage RFC 2047) et le format `Actions` impose ses propres
/// règles de guillemets pour les virgules et points-virgules. En JSON, tout est échappé par
/// `JSONEncoder`, sans règle maison. Voir https://docs.ntfy.sh/publish/#publish-as-json.
enum NtfyRequestBuilder {
    static let defaultServer = URL(string: "https://ntfy.sh/")!

    struct Payload: Encodable, Equatable {
        struct Action: Encodable, Equatable {
            var action: String
            var label: String
            var url: String
            var clear: Bool
        }

        var topic: String
        var message: String
        var title: String?
        var priority: Int?
        var tags: [String]?
        var click: String?
        var actions: [Action]?
    }

    static func payload(for message: PushMessage, topic: String) -> Payload {
        Payload(
            topic: topic,
            message: message.body.isEmpty ? message.title : message.body,
            title: message.title.nonEmptyTrimmed,
            priority: message.priority == .normal ? nil : message.priority.rawValue,
            tags: message.tags.isEmpty ? nil : message.tags,
            click: message.click?.absoluteString,
            // ntfy n'affiche que trois boutons.
            actions: message.actions.isEmpty ? nil : message.actions.prefix(3).map {
                Payload.Action(action: "view", label: $0.label, url: $0.url.absoluteString, clear: $0.clear)
            }
        )
    }

    static func request(for message: PushMessage, topic: String, server: URL = defaultServer) throws -> URLRequest {
        let topic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard NtfyTopic.isValid(topic) else { throw NtfyError.invalidTopic }
        var request = URLRequest(url: server)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        request.httpBody = try encoder.encode(payload(for: message, topic: topic))
        return request
    }
}
