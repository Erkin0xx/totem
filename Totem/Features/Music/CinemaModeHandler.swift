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

    func deactivate() async throws {
        guard let snapshot else { return }
        try await services.hue.restore(snapshot)
        self.snapshot = nil
        Log.music.info("Fin du film : \(snapshot.states.count, privacy: .public) lampes restaurées")
    }
}
