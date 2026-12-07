import Foundation

/// Notifications vers l'iPhone par ntfy.
@MainActor
protocol NotifierService: TotemService {
    /// Derniers messages envoyés, les plus récents d'abord.
    var recentMessages: [NtfyMessage] { get }

    /// Sans sujet configuré : `NtfyError.notConfigured`, rien n'est envoyé.
    func send(_ message: NtfyMessage) async throws
    /// Relit le sujet dans le trousseau, après son changement dans les Réglages.
    func reloadConfiguration()
}

extension NotifierService {
    func reloadConfiguration() {}
}

/// Notifications locales de l'iPad.
@MainActor
protocol LocalNotificationService: TotemService {
    func requestAuthorization() async
    func schedule(id: String, title: String, body: String, at date: Date) async throws
    func cancel(id: String)
}

@MainActor
@Observable
final class DemoNotifierService: NotifierService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var recentMessages: [NtfyMessage] = []

    func send(_ message: NtfyMessage) async throws {
        Log.notifications.info("ntfy démo : \(message.title, privacy: .public)")
        recentMessages.insert(message, at: 0)
        if recentMessages.count > 20 { recentMessages.removeLast() }
    }

    func reloadConfiguration() {}
}

@MainActor
@Observable
final class DemoLocalNotificationService: LocalNotificationService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var scheduled: [String: Date] = [:]

    func requestAuthorization() async {}

    func schedule(id: String, title: String, body: String, at date: Date) async throws {
        scheduled[id] = date
    }

    func cancel(id: String) {
        scheduled.removeValue(forKey: id)
    }
}

@MainActor
enum NotificationServicesFactory {
    static let isLiveAvailable = true

    static func makeNotifier(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any NotifierService {
        switch mode {
        case .demo: DemoNotifierService()
        case .live: LiveNtfyNotifier(secrets: environment.secrets, http: environment.http)
        }
    }

    static func makeLocal(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any LocalNotificationService {
        switch mode {
        case .demo: DemoLocalNotificationService()
        case .live: LiveLocalNotificationService(clock: environment.clock)
        }
    }
}
