#if DEBUG
import Foundation

/// En Debug seulement : `-TotemGuestCode 1234` pose un code de sortie du mode Invité de démo, pour ouvrir et
/// capturer l'écran Invité dans le simulateur sans rien écrire dans le trousseau. Le code passé en argument
/// l'emporte sur le trousseau ; un code qui n'a pas quatre chiffres est ignoré. Absent des builds Release.
struct DebugSecretOverlay: SecretStore {
    let base: any SecretStore
    let overrides: [SecretKey: String]

    init(base: any SecretStore, guestExitCode: String?) {
        self.base = base
        var overrides: [SecretKey: String] = [:]
        if let guestExitCode, GuestRules.isValidExitCode(guestExitCode) {
            overrides[.guestExitCode] = guestExitCode
        }
        self.overrides = overrides
    }

    /// Le trousseau seul s'il n'y a rien à surcharger.
    static func wrap(_ base: any SecretStore, defaults: UserDefaults = .standard) -> any SecretStore {
        let overlay = DebugSecretOverlay(base: base, guestExitCode: defaults.string(forKey: "TotemGuestCode"))
        guard !overlay.overrides.isEmpty else { return base }
        Log.app.info("Debug : code de sortie Invité de démo actif")
        return overlay
    }

    func string(for key: SecretKey) -> String? {
        overrides[key] ?? base.string(for: key)
    }

    func set(_ value: String?, for key: SecretKey) throws {
        try base.set(value, for: key)
    }
}
#endif
