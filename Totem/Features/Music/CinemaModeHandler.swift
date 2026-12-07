import Foundation

/// Provisoire (socle) : prend un instantané du salon, lance la scène cinéma, restaure à la fin.
/// Le lot Son le complète (mise en avant d'AirPlay, choix de la scène dans les Réglages).
@MainActor
final class CinemaModeHandler: HouseModeHandler {
    let mode = HouseMode.cinema
    private unowned let services: AppServices
    private var snapshot: LightSnapshot?

    init(services: AppServices) {
        self.services = services
    }

    func activate() async throws {
        let hue = services.hue
        let scene = services.settings.value.music.cinemaSceneId.flatMap { id in hue.scenes.first { $0.id == id } }
            ?? hue.scenes.first { $0.name.matchKey == "cinema" }
        guard let scene else { throw HueError.sceneNotFound }
        let lightIds = hue.lights.filter { $0.roomId == scene.roomId }.map(\.id)
        snapshot = hue.snapshot(lightIds)
        try await hue.activateScene(scene.id)
    }

    func deactivate() async throws {
        guard let snapshot else { return }
        try await services.hue.restore(snapshot)
        self.snapshot = nil
    }
}
