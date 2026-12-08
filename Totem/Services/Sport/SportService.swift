import Foundation
import os

extension SecretKey {
    static let apiSportsKey = SecretKey(rawValue: "sport.apiSportsKey")
}

extension Log {
    static let sport = Logger(subsystem: "fr.piegelin.totem", category: "sport")
}

/// Résultat du bouton « Tester » des Réglages.
struct SportTestOutcome: Equatable, Sendable {
    var success: Bool
    var message: String
}

@MainActor
protocol SportService: TotemService {
    /// F1 (Jolpica) et rugby (API-Sports), tels qu'en cache.
    var data: SportCache { get }
    var f1Status: FetchStatus { get }
    var rugbyStatus: FetchStatus { get }
    /// Clé API-Sports enregistrée : sans elle, pas de rugby.
    var isRugbyConfigured: Bool { get }
    /// Minuit du jour en cours à Paris, republié au changement de jour pour redessiner l'encart.
    var currentDay: Date { get }

    /// Lance les réveils. `attention` dit ce que l'écran montre ; rien n'est appelé sans regard.
    func start(attention: @escaping @MainActor () -> SportAttention)
    func stop()
    /// Réévalue tout de suite, par exemple à l'arrivée sur la page Sport.
    func wake() async
}

@MainActor
@Observable
final class DemoSportService: SportService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    let data: SportCache
    let f1Status = FetchStatus.loaded
    let rugbyStatus = FetchStatus.loaded
    let isRugbyConfigured = true
    let currentDay: Date

    init(clock: any AppClock, time: TimeContext) {
        data = SportDemoData.make(now: clock.now, time: time)
        currentDay = time.startOfDay(clock.now)
    }

    func start(attention: @escaping @MainActor () -> SportAttention) {}
    func stop() {}
    func wake() async {}
}

@MainActor
enum SportServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any SportService {
        switch mode {
        case .live: LiveSportService(environment: environment)
        case .demo: DemoSportService(clock: environment.clock, time: environment.time)
        }
    }
}
