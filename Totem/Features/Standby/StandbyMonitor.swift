import Foundation

/// Ouvre la Veille après N minutes sans interaction (`settings.value.screens.standbyAfterMinutes`).
/// Squelette : le lot Notifications et écrans écrit la surveillance.
@MainActor
final class StandbyMonitor {
    private unowned let services: AppServices

    init(services: AppServices) {
        self.services = services
    }

    func start() {}
    func stop() {}
}
