import Foundation

enum BatteryState: String, Sendable, Codable {
    case unknown, unplugged, charging, full

    var label: String {
        switch self {
        case .unknown: "Inconnue"
        case .unplugged: "Sur batterie"
        case .charging: "En charge"
        case .full: "Pleine, branchée"
        }
    }
}

@MainActor
protocol DeviceService: TotemService {
    /// 0 à 1, nil si inconnu (simulateur). iOS arrondit par pas de 5 %.
    var batteryLevel: Double? { get }
    /// Branché sur le secteur : en charge ou pleine.
    var isCharging: Bool { get }
    var batteryState: BatteryState { get }
    var brightness: Double { get }

    func start()
    func stop()
    func setBrightness(_ value: Double)
    func setIdleTimerDisabled(_ disabled: Bool)
}

/// Seule la démo simule le secteur : les automatisations la branchent sur l'état de la prise Hue factice.
@MainActor
protocol DevicePowerSimulating: AnyObject {
    func simulateExternalPower(_ powered: Bool)
}

/// Batterie simulée qui se vide sur batterie et se remplit branchée, en accéléré (1 % toutes les 15 s)
/// pour voir la coupure à 80 % et la remise à 30 % sans attendre des heures.
@MainActor
@Observable
final class DemoDeviceService: DeviceService, DevicePowerSimulating {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var batteryLevel: Double? = 0.64
    private(set) var isPowered = true
    private(set) var brightness = 1.0
    private(set) var idleTimerDisabled = false

    static let stepInterval: Duration = .seconds(15)

    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private var loop: Task<Void, Never>?

    init(clock: any AppClock = SystemClock()) {
        self.clock = clock
    }

    var isCharging: Bool { isPowered }

    var batteryState: BatteryState {
        guard let batteryLevel else { return .unknown }
        guard isPowered else { return .unplugged }
        return batteryLevel >= 1 ? .full : .charging
    }

    func start() {
        guard loop == nil else { return }
        let clock = self.clock
        loop = Task { [weak self] in
            while !Task.isCancelled {
                do { try await clock.sleep(for: Self.stepInterval) } catch { return }
                self?.step()
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    func step() {
        guard let level = batteryLevel else { return }
        let next = level + (isPowered ? 0.01 : -0.01)
        batteryLevel = (min(1, max(0.01, next)) * 100).rounded() / 100
    }

    func simulateExternalPower(_ powered: Bool) {
        isPowered = powered
    }

    func setBatteryLevel(_ level: Double?) {
        batteryLevel = level
    }

    func setBrightness(_ value: Double) { brightness = min(1, max(0, value)) }
    func setIdleTimerDisabled(_ disabled: Bool) { idleTimerDisabled = disabled }
}

@MainActor
enum DeviceServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any DeviceService {
        switch mode {
        case .live: LiveDeviceService()
        case .demo: DemoDeviceService(clock: environment.clock)
        }
    }
}
