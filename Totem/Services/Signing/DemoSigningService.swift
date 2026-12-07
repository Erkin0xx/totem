import Foundation

/// Profil factice qui expire dans 5 jours.
@MainActor
@Observable
final class DemoSigningService: SigningService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var profile: ProvisioningProfile?
    private let clock: any AppClock

    var expirationDate: Date? { profile?.expirationDate }

    init(clock: any AppClock) {
        self.clock = clock
        refresh()
    }

    func refresh() {
        let now = clock.now
        profile = ProvisioningProfile(
            name: "iOS Team Provisioning Profile: fr.piegelin.totem",
            teamName: "Équipe de démonstration",
            applicationIdentifier: "DEMO000000.fr.piegelin.totem",
            creationDate: now.addingTimeInterval(-2 * 86_400),
            expirationDate: now.addingTimeInterval(5 * 86_400),
            provisionedDeviceCount: 1
        )
    }
}
