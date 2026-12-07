import Foundation

/// Surveille par Bonjour la présence du Mac récepteur AirPlay (pastille « Geneva prête »).
@MainActor
protocol AirPlayMonitor: TotemService {
    var receiverVisible: Bool { get }
    var visibleReceivers: [String] { get }

    /// Démarre la recherche, ou change seulement le nom cherché si elle tourne déjà.
    func start(receiverName: String)
    func stop()
}

/// Récepteurs factices ; le Mac réglé est « visible » s'il fait partie de la liste (ou si aucun nom n'est réglé).
@MainActor
@Observable
final class DemoAirPlayMonitor: AirPlayMonitor {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var receiverVisible = true
    let serviceNames = ["MacBook d'Erki", "A1B2C3D4E5F6@MacBook d'Erki", "Salon (Apple TV)", "5C3E7A0B1D2F@HomePod"]

    var visibleReceivers: [String] { AirPlayNames.receivers(from: serviceNames) }

    func start(receiverName: String) {
        receiverVisible = receiverName.matchKey.isEmpty || AirPlayNames.isVisible(receiverName, among: serviceNames)
    }

    func stop() {}
}

@MainActor
enum AirPlayMonitorFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any AirPlayMonitor {
        switch mode {
        case .live: LiveAirPlayMonitor(clock: environment.clock)
        case .demo: DemoAirPlayMonitor()
        }
    }
}
