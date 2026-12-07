import Foundation

/// Minuteurs de cuisine en cours, partagés par toute l'app pour survivre à la fermeture du mode cuisine.
/// Squelette : le lot Supabase et cuisine écrit le décompte, la fin (son, lampe, notifications) et l'historique.
@MainActor
@Observable
final class KitchenTimerCenter {
    private(set) var timers: [KitchenTimer] = []
    @ObservationIgnored private unowned let services: AppServices

    init(services: AppServices) {
        self.services = services
    }

    func start() {}
    func stop() {}
}
