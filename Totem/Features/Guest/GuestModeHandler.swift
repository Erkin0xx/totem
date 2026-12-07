import Foundation

/// Provisoire (socle) : ouvre l'écran Invité. Le lot Écrans exige le code à 4 chiffres pour sortir.
@MainActor
final class GuestModeHandler: HouseModeHandler {
    let mode = HouseMode.guest
    private unowned let services: AppServices

    init(services: AppServices) {
        self.services = services
    }

    func activate() async throws {
        services.router.present(.guest)
    }

    func deactivate() async throws {
        services.router.dismiss(.guest)
    }
}
