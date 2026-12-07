import Foundation

/// Date d'expiration du profil de signature (compte gratuit : 7 jours).
@MainActor
protocol SigningService: TotemService {
    var expirationDate: Date? { get }

    func refresh()
}

@MainActor
@Observable
final class DemoSigningService: SigningService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var expirationDate: Date?
    private let clock: any AppClock

    init(clock: any AppClock) {
        self.clock = clock
        refresh()
    }

    func refresh() {
        expirationDate = clock.now.addingTimeInterval(5 * 86_400)
    }
}

@MainActor
enum SigningServiceFactory {
    static let isLiveAvailable = false

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any SigningService {
        DemoSigningService(clock: environment.clock)
    }
}
