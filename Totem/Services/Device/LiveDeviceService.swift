import UIKit

/// Batterie, luminosité et mise en veille de l'iPad.
///
/// La luminosité passe par l'écran de la `UIWindowScene` active : `UIScreen.main` est déprécié depuis iOS 16
/// (PLAN, point 8.11). Le simulateur n'a pas de batterie : `batteryLevel` y vaut -1, rendu ici par nil.
@MainActor
@Observable
final class LiveDeviceService: DeviceService {
    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.ok
    private(set) var batteryLevel: Double?
    private(set) var batteryState = BatteryState.unknown
    private(set) var brightness = 1.0

    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    var isCharging: Bool { batteryState == .charging || batteryState == .full }

    init() {}

    func start() {
        guard observers.isEmpty else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            UIDevice.batteryLevelDidChangeNotification,
            UIDevice.batteryStateDidChangeNotification,
            UIScreen.brightnessDidChangeNotification,
        ]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.read() }
            }
        }
        read()
    }

    func stop() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
    }

    func setBrightness(_ value: Double) {
        let clamped = min(1, max(0, value))
        guard let screen else {
            Log.device.notice("Luminosité non appliquée : aucune scène active")
            return
        }
        screen.brightness = CGFloat(clamped)
        brightness = clamped
    }

    func setIdleTimerDisabled(_ disabled: Bool) {
        UIApplication.shared.isIdleTimerDisabled = disabled
    }

    private var screen: UIScreen? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.screen
    }

    private func read() {
        let device = UIDevice.current
        let level = Double(device.batteryLevel)
        batteryLevel = level >= 0 ? level : nil
        batteryState = switch device.batteryState {
        case .unplugged: .unplugged
        case .charging: .charging
        case .full: .full
        case .unknown: .unknown
        @unknown default: .unknown
        }
        health = batteryLevel == nil ? .degraded("Batterie illisible sur cet appareil.") : .ok
        if let screen { brightness = Double(screen.brightness) }
    }
}
