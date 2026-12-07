import Foundation

/// Surveille par Bonjour la présence du Mac récepteur AirPlay (pastille « Geneva prête »).
@MainActor
protocol AirPlayMonitor: TotemService {
    var receiverVisible: Bool { get }
    var visibleReceivers: [String] { get }

    func start(receiverName: String)
    func stop()
}

@MainActor
@Observable
final class DemoAirPlayMonitor: AirPlayMonitor {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var receiverVisible = true
    let visibleReceivers = ["MacBook d'Erki", "Salon (Apple TV)", "HomePod"]

    func start(receiverName: String) {}
    func stop() {}
}

@MainActor
enum AirPlayMonitorFactory {
    static let isLiveAvailable = false

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any AirPlayMonitor {
        DemoAirPlayMonitor()
    }
}
