import Foundation

/// Provisoire (socle) : ouvre l'écran Bonne nuit. Le lot Écrans y met la routine (lumières, musique, écran).
@MainActor
final class GoodNightModeHandler: HouseModeHandler {
    let mode = HouseMode.goodNight
    private unowned let services: AppServices

    init(services: AppServices) {
        self.services = services
    }

    func activate() async throws {
        services.router.present(.goodNight)
    }

    func deactivate() async throws {
        services.router.dismiss(.goodNight)
    }
}
