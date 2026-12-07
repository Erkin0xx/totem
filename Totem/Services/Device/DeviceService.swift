import Foundation

@MainActor
protocol DeviceService: TotemService {
    /// 0 à 1, nil si inconnu (simulateur). iOS arrondit par pas de 5 %.
    var batteryLevel: Double? { get }
    var isCharging: Bool { get }
    var brightness: Double { get }

    func start()
    func stop()
    func setBrightness(_ value: Double)
    func setIdleTimerDisabled(_ disabled: Bool)
}

@MainActor
@Observable
final class DemoDeviceService: DeviceService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var batteryLevel: Double? = 0.64
    private(set) var isCharging = true
    private(set) var brightness = 1.0
    private(set) var idleTimerDisabled = false

    func start() {}
    func stop() {}
    func setBrightness(_ value: Double) { brightness = min(1, max(0, value)) }
    func setIdleTimerDisabled(_ disabled: Bool) { idleTimerDisabled = disabled }
}

@MainActor
enum DeviceServiceFactory {
    static let isLiveAvailable = false

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any DeviceService {
        DemoDeviceService()
    }
}
