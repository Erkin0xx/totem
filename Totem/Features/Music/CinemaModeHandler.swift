import Foundation

/// Mode cinéma : photographie les lampes de la pièce de la scène, lance la scène, restaure à « Fin du film ».
/// Déclenché depuis la page Musique ou par une commande de Claude (`HouseActions.activateMode(.cinema)`).
@MainActor
final class CinemaModeHandler: HouseModeHandler {
    let mode = HouseMode.cinema
    private unowned let services: AppServices
    private(set) var snapshot: LightSnapshot?

    init(services: AppServices) {
        self.services = services
    }

    func activate() async throws {
        let hue = services.hue
        guard hue.connection != .notConfigured else { throw HueError.notConnected }
        let scene = try CinemaRules.scene(in: hue.scenes, preferredId: services.settings.value.music.cinemaSceneId)
        // Relancé alors qu'il est déjà actif, ou deux fois à la fois (bouton et commande de Claude) :
        // seul le premier instantané, pris avant le film, est gardé.
        let taken = snapshot == nil ? hue.snapshot(CinemaRules.lightIds(for: scene, lights: hue.lights)) : nil
        try await hue.activateScene(scene.id)
        if let taken, snapshot == nil { snapshot = taken }
        // Page Musique dessous, sans fermer un écran ouvert (Invité, Réglages).
        services.router.page = .music
        Log.music.info("Mode cinéma : scène \(scene.name, privacy: .public)")
    }

    /// Une lampe qui ne répond pas (débranchée) ne doit pas bloquer la fin du film : le mode se termine quand
    /// même, et l'erreur dit que certaines lampes n'ont pas suivi (`ModeController.deactivate`).
    func deactivate() async throws {
        guard let snapshot else { return }
        self.snapshot = nil
        do {
            try await services.hue.restore(snapshot)
        } catch {
            Log.music.error("Fin du film incomplète : \(error.localizedDescription, privacy: .public)")
            throw CinemaModeError.partialRestore
        }
        Log.music.info("Fin du film : \(snapshot.states.count, privacy: .public) lampes restaurées")
    }

    func abandon() {
        snapshot = nil
    }
}
