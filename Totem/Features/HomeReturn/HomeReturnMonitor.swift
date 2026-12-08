import SwiftUI

/// Ramène à l'accueil après N minutes sans interaction (`settings.value.screens.homeReturnAfterMinutes`),
/// en fermant pages, Réglages et écrans plein écran ; les exceptions sont dans `HomeReturnRules`.
///
/// L'interaction est lue dans `router.lastInteraction`. Le socle ne la note que sur un toucher
/// des pages ; `InteractionTracker` la note aussi pour tout toucher de la fenêtre (balayages,
/// écrans plein écran comme les Réglages, feuilles), sans intercepter les gestes.
@MainActor
final class HomeReturnMonitor {
    /// Fréquence de la vérification : le retour arrive au plus 15 s après l'échéance.
    static let pollInterval: Duration = .seconds(15)

    private unowned let services: AppServices
    private var loop: Task<Void, Never>?
    private let tracker = InteractionTracker()
    private(set) var lastReturn: Date?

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

    var state: HomeReturnState {
        let router = services.router
        return HomeReturnState(
            page: router.page,
            screen: router.screen,
            isTimerRinging: !(services.kitchenTimers?.ringing.isEmpty ?? true),
            isGoodNightMode: services.modes.isActive(.goodNight),
            isGuestMode: services.modes.isActive(.guest)
        )
    }

    /// Ramène à l'accueil si c'est dû. Vrai si le retour vient d'avoir lieu.
    @discardableResult
    func evaluate() -> Bool {
        let router = services.router
        let now = services.environment.clock.now
        guard HomeReturnRules.shouldReturn(now: now, lastInteraction: router.lastInteraction, lastReturn: lastReturn,
                                           afterMinutes: services.settings.value.screens.homeReturnAfterMinutes,
                                           state: state) else { return false }
        lastReturn = now
        if router.returnHome() { Log.app.info("Retour à l'accueil après inactivité") }
        return true
    }
}

extension View {
    /// Ferme une feuille ou une bulle ouverte depuis une page lors du retour automatique à l'accueil :
    /// elle resterait sinon affichée par-dessus l'accueil.
    func onHomeReturn(perform action: @escaping () -> Void) -> some View {
        modifier(HomeReturnObserver(action: action))
    }
}

private struct HomeReturnObserver: ViewModifier {
    @Environment(AppServices.self) private var services
    let action: () -> Void

    func body(content: Content) -> some View {
        content.onChange(of: services.router.homeReturns) { action() }
    }
}
