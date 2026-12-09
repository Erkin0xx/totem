import Foundation

enum Page: String, CaseIterable, Identifiable, Hashable, Sendable {
    case home, plan, music, recipes, weather, sport, trips, life

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Accueil"
        case .plan: "Plan"
        case .music: "Musique"
        case .recipes: "Recettes"
        case .weather: "Météo"
        case .sport: "Sport"
        case .trips: "Trajets"
        case .life: "Quotidien"
        }
    }
}

/// Écrans dédiés, ouverts en plein écran par-dessus les pages.
enum Screen: Identifiable, Hashable, Sendable {
    case settings
    case goodNight
    case guest
    case cooking(Recipe.ID)
    case energy
    /// Liste de courses en plein écran, ouverte depuis la carte de la page Recettes.
    case shopping
    case fireplace
    /// Réveils de demain, ouverts depuis le menu lune de la barre de navigation.
    case wakeAlarms

    var id: String {
        switch self {
        case .settings: "settings"
        case .goodNight: "goodNight"
        case .guest: "guest"
        case .cooking(let id): "cooking-\(id.uuidString)"
        case .energy: "energy"
        case .shopping: "shopping"
        case .fireplace: "fireplace"
        case .wakeAlarms: "wakeAlarms"
        }
    }

    /// Bonne nuit > Invité > écrans ouverts à la main. L'écran noir d'absence ferme les derniers.
    var priority: Int {
        switch self {
        case .goodNight: 4
        case .guest: 3
        case .settings, .cooking, .energy, .shopping, .fireplace, .wakeAlarms: 1
        }
    }
}

@MainActor
@Observable
final class AppRouter {
    var page: Page? = .home {
        didSet { if page != oldValue { noteNavigation() } }
    }
    private(set) var screen: Screen? {
        didSet { if screen != oldValue { noteNavigation() } }
    }
    /// Écran noir quand la maison est vide, levé à l'arrivée ou au toucher. Il est dessiné sous les
    /// écrans dédiés : l'activer ferme les écrans ouverts à la main, pas Invité ni Bonne nuit.
    var isBlackout = false {
        didSet {
            if isBlackout, let screen, screen.priority < Screen.guest.priority { self.screen = nil }
        }
    }
    private(set) var lastInteraction: Date
    /// Compte les retours automatiques à l'accueil : les feuilles ouvertes depuis une page s'y ferment.
    private(set) var homeReturns = 0
    /// Dernière activité : toucher, ou page et écran changés par le code (mode activé, Bonne nuit qui
    /// rend la main). Le retour automatique à l'accueil n'en est pas une.
    @ObservationIgnored private(set) var lastActivity: Date
    /// Compte les activités : le retour automatique se compare à ce compteur, pas aux dates,
    /// qu'une horloge qui recule rendrait trompeuses.
    @ObservationIgnored private(set) var activityCount = 0
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private var isReturningHome = false

    init(now: Date = Date(), clock: any AppClock = SystemClock()) {
        lastInteraction = now
        lastActivity = now
        self.clock = clock
    }

    /// Ouvre un écran sauf si un écran plus prioritaire est déjà affiché.
    @discardableResult
    func present(_ target: Screen) -> Bool {
        if let screen, screen.priority > target.priority { return false }
        screen = target
        return true
    }

    /// Vrai du lancement à la réouverture du mode Invité resté actif : les pages d'Erki restent cachées
    /// pendant les premières images, avant que l'écran Invité ne soit présenté.
    var isRestoringGuest = false

    /// Endroit à montrer à la prochaine ouverture des Réglages, lu une seule fois par `SettingsView`.
    private(set) var requestedSettingsRoute: SettingsRoute?

    /// Ouvre les Réglages sur une entrée (code du mode Invité à saisir, Wi-Fi à renseigner).
    @discardableResult
    func presentSettings(_ section: SettingsSection) -> Bool {
        presentSettings(SettingsRoute(section))
    }

    /// Ouvre les Réglages sur une sous-page (réveils à déclarer).
    @discardableResult
    func presentSettings(_ subpage: SettingsSubpage) -> Bool {
        presentSettings(SettingsRoute(subpage))
    }

    @discardableResult
    func presentSettings(_ route: SettingsRoute) -> Bool {
        guard present(.settings) else { return false }
        requestedSettingsRoute = route
        return true
    }

    func takeRequestedSettingsRoute() -> SettingsRoute? {
        guard let route = requestedSettingsRoute else { return nil }
        requestedSettingsRoute = nil
        return route
    }

    func dismiss(_ target: Screen? = nil) {
        guard let current = screen else { return }
        if let target, target != current { return }
        screen = nil
    }

    func show(_ page: Page) {
        screen = nil
        self.page = page
    }

    func noteInteraction(at date: Date) {
        lastInteraction = date
        noteActivity(at: date)
    }

    private func noteNavigation() {
        guard !isReturningHome else { return }
        noteActivity(at: clock.now)
    }

    private func noteActivity(at date: Date) {
        lastActivity = date
        activityCount += 1
    }

    /// Retour à l'accueil après inactivité : ferme l'écran dédié et les feuilles des pages.
    /// Vrai si la page ou l'écran a changé.
    @discardableResult
    func returnHome() -> Bool {
        let changed = screen != nil || page != .home
        isReturningHome = true
        defer { isReturningHome = false }
        if screen != nil { screen = nil }
        if page != .home { page = .home }
        homeReturns += 1
        return changed
    }
}
