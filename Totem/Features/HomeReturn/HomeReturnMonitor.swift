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
    /// Ferme une feuille ou une bulle ouverte depuis une page lors du retour automatique à l'accueil :
    /// elle resterait sinon affichée par-dessus l'accueil.
    func onHomeReturn(perform action: @escaping () -> Void) -> some View {
        modifier(HomeReturnObserver(action: action))
    }
}

extension View {
    /// Comme `onHomeReturn`, et aussi quand un écran dédié s'ouvre par-dessus (Invité ou Bonne nuit déclenchés à
    /// distance) ou quand le voile d'absence s'allume. Pour les feuilles et fenêtres qui montrent des données
    /// privées (messages, agenda, cartes repliées, QR) : elles ne doivent pas rester sous Invité ni réapparaître
    /// à son départ, et une feuille ouverte empêcherait l'écran dédié de se présenter.
    func onHomeReturnOrCover(perform action: @escaping () -> Void) -> some View {
        modifier(HomeReturnObserver(action: action, includesCover: true))
    }
}

private struct HomeReturnObserver: ViewModifier {
    @Environment(AppServices.self) private var services
    let action: () -> Void
    var includesCover = false

    func body(content: Content) -> some View {
        let router = services.router
        content
            .onChange(of: router.homeReturns) { action() }
            .onChange(of: includesCover && router.screen != nil) { _, covered in
                if covered { action() }
            }
            .onChange(of: includesCover && router.isBlackout) { _, blackout in
                if blackout { action() }
            }
    }
}
