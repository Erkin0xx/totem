import SwiftUI

/// Ramène à l'accueil après N minutes sans interaction (`settings.value.screens.homeReturnAfterMinutes`),
/// en fermant pages, Réglages et écrans plein écran ; les exceptions sont dans `HomeReturnRules`.
///
/// L'activité est lue dans `router.lastActivity` : pages ou écrans changés par le code, et touchers.
/// Le socle ne note ces derniers que sur les pages ; `InteractionTracker` les note pour toute la fenêtre
/// (balayages, écrans plein écran comme les Réglages, feuilles), sans intercepter les gestes.
@MainActor
final class HomeReturnMonitor {
    /// Fréquence de la vérification : le retour arrive au plus 15 s après l'échéance.
    static let pollInterval: Duration = .seconds(15)

    private unowned let services: AppServices
    private var loop: Task<Void, Never>?
    private let tracker = InteractionTracker()
    /// Compteur d'activité du routeur au dernier retour.
    private(set) var returnedFor: Int?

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
        guard HomeReturnRules.shouldReturn(now: services.environment.clock.now, lastActivity: router.lastActivity,
                                           activityCount: router.activityCount, returnedFor: returnedFor,
                                           afterMinutes: services.settings.value.screens.homeReturnAfterMinutes,
                                           state: state) else { return false }
        returnedFor = router.activityCount
        if router.returnHome() { Log.app.info("Retour à l'accueil après inactivité") }
        return true
    }
}

extension View {
    /// Lors du retour automatique à l'accueil seulement. Les feuilles et bulles prennent `onHomeReturnOrCover` ;
    /// celui-ci reste pour un état de page qui doit survivre à un écran ouvert par-dessus (mode placement du Plan).
    func onHomeReturn(perform action: @escaping () -> Void) -> some View {
        modifier(HomeReturnObserver(action: action))
    }
}

extension View {
    /// Comme `onHomeReturn`, et aussi dès que l'écran affiché n'est plus celui où la vue a été ouverte (Invité ou
    /// Bonne nuit déclenchés à distance par-dessus une page ou les Réglages, écran ouvert à la main par-dessus une
    /// page) ou quand le voile d'absence s'allume. Pour toutes les feuilles, bulles, confirmations et QR : une
    /// présentation restée ouverte empêcherait l'écran dédié de se présenter, et celles qui montrent des données
    /// privées réapparaîtraient au départ d'Invité.
    func onHomeReturnOrCover(perform action: @escaping () -> Void) -> some View {
        modifier(HomeReturnObserver(action: action, includesCover: true))
    }
}

extension EnvironmentValues {
    /// Écran dédié qui contient la vue, nil sur les pages. Posé par l'hôte des écrans (`RootView`).
    @Entry var hostScreen: Screen?
}

private struct HomeReturnObserver: ViewModifier {
    @Environment(AppServices.self) private var services
    @Environment(\.hostScreen) private var hostScreen
    let action: () -> Void
    var includesCover = false

    func body(content: Content) -> some View {
        let router = services.router
        let closes = includesCover
            && HomeReturnRules.closesOverlay(origin: hostScreen, screen: router.screen, isBlackout: router.isBlackout)
        content
            .onChange(of: router.homeReturns) { action() }
            .onChange(of: closes) { _, closes in
                if closes { action() }
            }
    }
}
