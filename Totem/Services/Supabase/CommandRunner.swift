import Foundation

/// Exécute les commandes de Claude via `HouseActions`. Squelette : le lot Supabase et cuisine
/// ajoute la liste blanche, l'expiration à 10 minutes et la mise à jour du statut.
@MainActor
final class CommandRunner {
    private let commands: any CommandsService
    private let house: any HouseActions
    private let clock: any AppClock

    init(commands: any CommandsService, house: any HouseActions, clock: any AppClock) {
        self.commands = commands
        self.house = house
        self.clock = clock
    }

    func start() {}
    func stop() {}
}
