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
    case standby
    case goodNight
    case guest
    case cooking(Recipe.ID)
    case wifiQR
    case energy
    case fireplace

    var id: String {
        switch self {
        case .settings: "settings"
        case .standby: "standby"
        case .goodNight: "goodNight"
        case .guest: "guest"
        case .cooking(let id): "cooking-\(id.uuidString)"
        case .wifiQR: "wifiQR"
        case .energy: "energy"
        case .fireplace: "fireplace"
        }
    }

    /// Bonne nuit > Invité > Veille > écrans ouverts à la main. L'écran noir d'absence ferme les deux derniers.
    var priority: Int {
        switch self {
        case .goodNight: 4
        case .guest: 3
        case .standby: 2
        case .settings, .cooking, .wifiQR, .energy, .fireplace: 1
        }
    }
}

@MainActor
@Observable
final class AppRouter {
    var page: Page? = .home
    private(set) var screen: Screen?
    /// Écran noir quand la maison est vide, levé à l'arrivée ou au toucher. Il est dessiné sous les
    /// écrans dédiés : l'activer ferme la Veille et les écrans ouverts à la main, pas Invité ni Bonne nuit.
    var isBlackout = false {
        didSet {
            if isBlackout, let screen, screen.priority <= Screen.standby.priority { self.screen = nil }
        }
    }
    private(set) var lastInteraction: Date

    init(now: Date = Date()) {
        lastInteraction = now
    }

    /// Ouvre un écran sauf si un écran plus prioritaire est déjà affiché.
    @discardableResult
    func present(_ target: Screen) -> Bool {
        if let screen, screen.priority > target.priority { return false }
        screen = target
        return true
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
    }
}
