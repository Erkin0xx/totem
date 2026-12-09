import SwiftUI

/// Mode Invité : écran dédié qui masque agenda, messages et énergie, sortie par code à 4 chiffres.
/// Sans code réglé, le mode refuse de s'ouvrir : n'importe quel invité pourrait en sortir.
///
/// L'écran Invité passe devant tout sauf Bonne nuit (priorité du routeur) : Réglages,
/// mode cuisine et énergie ne peuvent pas s'ouvrir par-dessus. Bonne nuit le remet en partant.
@MainActor
@Observable
final class GuestModeHandler: HouseModeHandler {
    static let exitGuardKey = "guest.exitGuard"
    static let activeKey = "guest.active"

    let mode = HouseMode.guest
    private(set) var exitGuard: GuestExitGuard
    @ObservationIgnored private unowned let services: AppServices

    init(services: AppServices) {
        self.services = services
        let environment = services.environment
        exitGuard = (environment.store.load(GuestExitGuard.self, key: Self.exitGuardKey) ?? GuestExitGuard())
            .capped(at: environment.clock.now)
        // Lu tout de suite, à la construction des services : la réouverture attend le démarrage, les pages non.
        services.router.isRestoringGuest = Self.wasActive(in: environment.store)
    }

    /// Vrai si le mode Invité était ouvert quand l'app s'est arrêtée.
    static func wasActive(in store: any LocalStore) -> Bool {
        store.load(Bool.self, key: activeKey) ?? false
    }

    /// À appeler une fois au démarrage, après l'enregistrement des modes : rouvre le mode Invité
    /// s'il était ouvert, pour qu'un redémarrage de l'app ne serve pas de sortie.
    static func restoreIfNeeded(_ services: AppServices) async {
        defer { services.router.isRestoringGuest = false }
        guard wasActive(in: services.environment.store) else { return }
        do {
            try await services.modes.activate(.guest)
            Log.app.info("Mode Invité rouvert au démarrage")
        } catch {
            Log.app.error("Mode Invité non rouvert : \(error.localizedDescription, privacy: .public)")
            services.environment.store.remove(key: activeKey)
        }
    }

    static func current(_ services: AppServices) -> GuestModeHandler? {
        services.modes.handler(for: .guest) as? GuestModeHandler
    }

    /// Activation depuis l'interface (Réglages, menu lune). Sans code de sortie, ouvre les Réglages sur la
    /// section Mode invité pour le saisir. La commande Claude `mode.activate` passe par `activate()` et échoue.
    static func activateOrAskForCode(_ services: AppServices) async {
        switch GuestRules.activation(exitCode: services.environment.secrets.string(for: .guestExitCode)) {
        case .askForCode:
            services.router.presentSettings(SettingsRoute(.guests, target: .exitCode))
        case .activate:
            do {
                try await services.house.activateMode(.guest)
            } catch {
                Log.app.error("Mode Invité refusé : \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    var requiresCode: Bool {
        GuestRules.validExitCode(services.environment.secrets.string(for: .guestExitCode)) != nil
    }

    /// Présente l'écran Invité sans animation : une transition laisserait voir les pages d'Erki derrière.
    static func presentWithoutAnimation(_ services: AppServices, _ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }

    func activate() async throws {
        guard requiresCode else {
            Log.app.notice("Mode Invité refusé : aucun code de sortie")
            throw GuestModeError.noExitCode
        }
        Self.presentWithoutAnimation(services) { services.router.present(.guest) }
        persist(true, key: Self.activeKey)
        Log.app.info("Mode Invité ouvert")
    }

    func deactivate() async throws {
        services.router.dismiss(.guest)
        services.environment.store.remove(key: Self.activeKey)
    }

    /// Vérifie le code ; juste, quitte le mode.
    func attemptExit(code: String) async -> GuestExitGuard.Outcome {
        let expected = GuestRules.validExitCode(services.environment.secrets.string(for: .guestExitCode))
        let outcome = exitGuard.attempt(code, expected: expected, at: services.environment.clock.now)
        persist(exitGuard, key: Self.exitGuardKey)
        switch outcome {
        case .accepted:
            do {
                try await services.modes.deactivate(.guest)
            } catch {
                Log.app.error("Sortie du mode Invité en échec : \(error.localizedDescription, privacy: .public)")
            }
        case .rejected(let remaining):
            Log.app.info("Mode Invité : code faux, \(remaining) essais avant attente")
        case .locked(let until):
            Log.app.info("Mode Invité : sortie bloquée \(Int(until.timeIntervalSince(self.services.environment.clock.now))) s")
        }
        return outcome
    }

    private func persist(_ value: some Encodable, key: String) {
        do {
            try services.environment.store.save(value, key: key)
        } catch {
            Log.storage.error("Mode Invité : \(key, privacy: .public) non enregistré, \(error.localizedDescription, privacy: .public)")
        }
    }
}
