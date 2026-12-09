import Foundation

/// Publication réelle sur ntfy.sh. Le sujet vient du trousseau et n'apparaît jamais dans les logs.
@MainActor
@Observable
final class LiveNtfyNotifier: NotifierService {
    static let historyLimit = 20

    let mode = ServiceMode.live
    private(set) var health: ServiceHealth = .loading
    private(set) var recentMessages: [PushMessage] = []

    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let http: any HTTPTransport
    @ObservationIgnored private let server: URL
    @ObservationIgnored private var topic: String?

    init(secrets: any SecretStore, http: any HTTPTransport, server: URL = NtfyRequestBuilder.defaultServer) {
        self.secrets = secrets
        self.http = http
        self.server = server
        reloadConfiguration()
    }

    /// Faux aussi avec un sujet invalide : aucun envoi ne pourrait partir.
    var isConfigured: Bool { topic.map(NtfyTopic.isValid) ?? false }

    func reloadConfiguration() {
        topic = secrets.string(for: .ntfyTopic)?.nonEmptyTrimmed
        switch topic {
        case nil: health = .notConfigured("Sujet ntfy à saisir dans Réglages, iPhone, Notifications.")
        case let topic? where !NtfyTopic.isValid(topic): health = .notConfigured(NtfyError.invalidTopic.localizedDescription)
        default: health = .ok
        }
    }

    func send(_ message: PushMessage) async throws {
        guard let topic else {
            Log.notifications.info("ntfy non configuré, message non envoyé : \(message.title, privacy: .public)")
            throw NtfyError.notConfigured
        }
        let request = try NtfyRequestBuilder.request(for: message, topic: topic, server: server)
        do {
            let (_, response) = try await http.data(for: request)
            guard (200..<300).contains(response.statusCode) else {
                throw HTTPError.status(response.statusCode, nil)
            }
        } catch {
            health = .degraded("Dernier envoi en échec : \(error.localizedDescription)")
            Log.notifications.error("ntfy en échec, \(message.title, privacy: .public) : \(error.localizedDescription, privacy: .public)")
            throw error
        }
        health = .ok
        Log.notifications.info("ntfy envoyé : \(message.title, privacy: .public)")
        recentMessages.insert(message, at: 0)
        if recentMessages.count > Self.historyLimit { recentMessages.removeLast() }
    }
}
