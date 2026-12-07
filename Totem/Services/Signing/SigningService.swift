import Foundation

/// Date d'expiration du profil de signature (compte gratuit : 7 jours).
@MainActor
protocol SigningService: TotemService {
    var expirationDate: Date? { get }
    /// Profil lu, nil s'il est absent ou illisible.
    var profile: ProvisioningProfile? { get }

    func refresh()
}

@MainActor
enum SigningServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any SigningService {
        switch mode {
        case .live: LiveSigningService()
        case .demo: DemoSigningService(clock: environment.clock)
        }
    }
}
