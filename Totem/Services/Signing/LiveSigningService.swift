import Foundation

/// Lit `embedded.mobileprovision` dans le paquet de l'app. Absent du simulateur et des builds
/// non signés ; SideStore le remplace à chaque rafraîchissement.
@MainActor
@Observable
final class LiveSigningService: SigningService {
    let mode = ServiceMode.live
    private(set) var health: ServiceHealth = .loading
    private(set) var profile: ProvisioningProfile?
    @ObservationIgnored private let loadProfileData: @Sendable () -> Data?
    @ObservationIgnored private let isSimulator: Bool

    var expirationDate: Date? { profile?.expirationDate }

    init(loadProfileData: @escaping @Sendable () -> Data? = LiveSigningService.bundleProfileData,
         isSimulator: Bool = LiveSigningService.runsInSimulator) {
        self.loadProfileData = loadProfileData
        self.isSimulator = isSimulator
        refresh()
    }

    func refresh() {
        guard let data = loadProfileData() else {
            profile = nil
            if isSimulator {
                health = .notConfigured("Pas de profil dans le simulateur")
            } else {
                health = .unavailable("Profil de signature introuvable dans l'app")
                Log.signing.error("embedded.mobileprovision absent")
            }
            return
        }
        guard let parsed = ProvisioningProfile.parse(data) else {
            profile = nil
            health = .degraded("Profil de signature illisible")
            Log.signing.error("Profil illisible, \(data.count, privacy: .public) octets")
            return
        }
        if parsed != profile {
            Log.signing.info("Profil lu, expiration \(parsed.expirationDate, privacy: .public)")
        }
        profile = parsed
        health = .ok
    }

    nonisolated static let bundleProfileData: @Sendable () -> Data? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") else { return nil }
        return try? Data(contentsOf: url)
    }

    nonisolated static var runsInSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }
}
