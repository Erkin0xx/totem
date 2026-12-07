import Foundation
import UserNotifications

/// Notifications locales de l'iPad (fin de minuteur). L'autorisation n'est demandée qu'au premier
/// usage (premier minuteur), pas au lancement : la question arrive quand elle a un sens.
@MainActor
@Observable
final class LiveLocalNotificationService: LocalNotificationService {
    let mode = ServiceMode.live
    private(set) var health: ServiceHealth = .ok

    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private let presenter = ForegroundPresenter()

    init(clock: any AppClock) {
        self.clock = clock
        center.delegate = presenter
        Task { [weak self] in await self?.refreshStatus() }
    }

    func requestAuthorization() async {
        let status = await center.notificationSettings().authorizationStatus
        guard status == .notDetermined else {
            apply(status)
            return
        }
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            Log.notifications.info("Notifications locales \(granted ? "autorisées" : "refusées", privacy: .public)")
        } catch {
            Log.notifications.error("Demande d'autorisation en échec : \(error.localizedDescription, privacy: .public)")
        }
        await refreshStatus()
    }

    func schedule(id: String, title: String, body: String, at date: Date) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let interval = max(1, date.timeIntervalSince(clock.now))
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    func cancel(id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    private func refreshStatus() async {
        apply(await center.notificationSettings().authorizationStatus)
    }

    private func apply(_ status: UNAuthorizationStatus) {
        switch status {
        case .denied:
            health = .notConfigured("Notifications refusées : Réglages de l'iPad, Notifications, Totem.")
        default:
            health = .ok
        }
    }
}

/// Totem est toujours au premier plan (mode borne) : sans ce délégué, iOS n'afficherait jamais
/// la notification d'un minuteur pendant qu'une autre page est à l'écran. Pas de son ici, le
/// minuteur sonne déjà lui-même.
private final class ForegroundPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
