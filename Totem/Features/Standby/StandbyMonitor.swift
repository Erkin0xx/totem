import Foundation

/// Ouvre la Veille après N minutes sans interaction (`settings.value.screens.standbyAfterMinutes`).
///
/// L'interaction est lue dans `router.lastInteraction`. Le socle ne la note que sur un toucher
/// des pages ; `InteractionTracker` la note aussi pour tout toucher de la fenêtre (balayages,
/// écrans plein écran comme les Réglages), sans intercepter les gestes.
@MainActor
final class StandbyMonitor {
    /// Fréquence de la vérification : la Veille arrive au plus 15 s après l'échéance.
    static let pollInterval: Duration = .seconds(15)

    private unowned let services: AppServices
    private var loop: Task<Void, Never>?
    private let tracker = InteractionTracker()

    init(services: AppServices) {
        self.services = services
    }

    func start() {
        guard loop == nil else { return }
        let router = services.router
        let clock = services.environment.clock
        tracker.onTouch = { router.noteInteraction(at: clock.now) }
        tracker.installIfNeeded()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await clock.sleep(for: Self.pollInterval)
                } catch {
                    return
                }
                guard let self else { return }
                self.tracker.installIfNeeded()
                self.evaluate()
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    var blockers: StandbyBlockers {
        let router = services.router
        let modes = services.modes
        var isCooking = false
        if case .cooking = router.screen { isCooking = true }
        return StandbyBlockers(
            isTimerRinging: !(services.kitchenTimers?.ringing.isEmpty ?? true),
            isCooking: isCooking,
            isGuestMode: modes.isActive(.guest) || router.screen == .guest,
            isGoodNight: modes.isActive(.goodNight) || router.screen == .goodNight,
            isBlackout: router.isBlackout,
            isStandbyShown: router.screen == .standby,
            isFireplace: router.screen == .fireplace
        )
    }

    /// Ouvre la Veille si elle est due. Vrai si elle vient de s'ouvrir.
    @discardableResult
    func evaluate() -> Bool {
        let router = services.router
        guard StandbyRules.shouldEnter(now: services.environment.clock.now, lastInteraction: router.lastInteraction,
                                       afterMinutes: services.settings.value.screens.standbyAfterMinutes,
                                       blockers: blockers) else { return false }
        let opened = router.present(.standby)
        if opened { Log.app.info("Veille ouverte") }
        return opened
    }
}
