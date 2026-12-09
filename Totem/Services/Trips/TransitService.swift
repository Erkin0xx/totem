import Foundation

extension SecretKey {
    static let tisseoKey = SecretKey(rawValue: "trips.tisseoKey")
}

/// Prochains passages et perturbations Tisséo. Le service n'a pas de minuterie : la page Trajets
/// et la carte d'accueil l'appellent tant qu'elles sont affichées (voir `TransitRefreshLoop`), et
/// `refresh` décide lui-même s'il faut vraiment appeler Tisséo.
@MainActor
protocol TransitService: TotemService {
    var board: TransitBoard? { get }
    var status: FetchStatus { get }
    /// Arrêts réellement suivis par ce service, dans l'ordre d'affichage.
    var choices: [TransitStopChoice] { get }

    /// Appelle Tisséo si la cadence le permet ; `force` pour le bouton Actualiser.
    /// `minimumInterval` ralentit la cadence (carte d'accueil), sans jamais l'accélérer.
    func refresh(force: Bool, minimumInterval: TimeInterval?) async
    /// Relit les réglages (clé, arrêts) sans appeler le réseau ; le prochain rafraîchissement
    /// d'une vue affichée fera l'appel.
    func reconfigure()
    func searchStops(_ term: String) async throws(TisseoError) -> [TransitStop]
    func routes(at stop: TransitStop) async throws(TisseoError) -> [TransitRoute]
    func testConnection() async -> TransitTestOutcome
}

extension TransitService {
    func refresh(force: Bool) async {
        await refresh(force: force, minimumInterval: nil)
    }
}

enum TransitDisplayRules {
    /// La carte d'accueil reste cachée tant que la clé ou l'arrêt manque.
    static func showsHomeCard(health: ServiceHealth, choices: [TransitStopChoice]) -> Bool {
        if case .notConfigured = health { return false }
        return !choices.isEmpty
    }
}

@MainActor
@Observable
final class DemoTransitService: TransitService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var board: TransitBoard?
    private(set) var status = FetchStatus.idle
    private let clock: any AppClock
    private let time: TimeContext
    private let settings: SettingsStore

    init(clock: any AppClock, time: TimeContext, settings: SettingsStore) {
        self.clock = clock
        self.time = time
        self.settings = settings
        build()
    }

    /// Les arrêts de démo réglés, sinon Arènes. Un arrêt réel n'a pas d'horaire de démo : il est remplacé.
    var choices: [TransitStopChoice] {
        let demo = settings.value.trips.stops.filter { $0.stop.id.hasPrefix(DemoTransitData.idPrefix) }
        return demo.isEmpty ? DemoTransitData.defaultChoices : demo
    }

    func refresh(force: Bool, minimumInterval: TimeInterval?) async { build() }

    func reconfigure() { build() }

    func searchStops(_ term: String) async throws(TisseoError) -> [TransitStop] {
        guard let term = TransitSettingsRules.searchTerm(term) else { throw .searchTooShort }
        return DemoTransitData.search(term)
    }

    func routes(at stop: TransitStop) async throws(TisseoError) -> [TransitRoute] {
        DemoTransitData.routes(at: stop, now: clock.now, time: time)
    }

    func testConnection() async -> TransitTestOutcome {
        TransitTestOutcome(success: true, message: "Mode Démo : aucun appel à Tisséo. Passer Trajets en Réel dans Réglages, Avancé.")
    }

    private func build() {
        let now = clock.now
        board = TransitBoard(
            departures: DemoTransitData.departures(at: choices, now: now, time: time),
            disruptions: DemoTransitData.disruptions,
            fetchedAt: now
        )
        status = .loaded
    }
}

@MainActor
enum TransitServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any TransitService {
        switch mode {
        case .live: LiveTransitService(environment: environment, settings: settings)
        case .demo: DemoTransitService(clock: environment.clock, time: environment.time, settings: settings)
        }
    }
}
