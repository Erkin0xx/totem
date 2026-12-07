import Foundation

/// Moteur des automatisations horaires, évalué à chaque minute au premier plan.
/// Squelette : le lot Automatisations écrit les règles.
@MainActor
final class AutomationEngine {
    private unowned let services: AppServices

    init(services: AppServices) {
        self.services = services
    }

    func start() {}
    func stop() {}
}
