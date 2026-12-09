import Foundation

/// Seule porte d'entrée des commandes de Claude et des automatisations vers la maison.
@MainActor
protocol HouseActions: AnyObject {
    func allOff() async throws
    func activateScene(named name: String, room: String?) async throws
    /// `on` nil avec une luminosité : la pièce s'allume.
    func setRoom(named name: String, on: Bool?, brightness: Int?) async throws
    func music(_ action: MusicAction) async throws
    func activateMode(_ mode: HouseMode) async throws
    func deactivateMode(_ mode: HouseMode) async throws
}

enum HouseActionError: LocalizedError, Equatable {
    case roomNotFound(String)
    case sceneNotFound(String)
    case ambiguousScene(String)
    case modeUnavailable(HouseMode)
    case nothingToChange

    var errorDescription: String? {
        switch self {
        case .roomNotFound(let name): "Pièce introuvable : \(name)."
        case .sceneNotFound(let name): "Scène introuvable : \(name)."
        case .ambiguousScene(let name): "Plusieurs scènes s'appellent \(name) : préciser la pièce."
        case .modeUnavailable(let mode): "Le mode \(mode.label) n'est pas disponible."
        case .nothingToChange: "Aucun changement demandé."
        }
    }
}

@MainActor
final class HouseController: HouseActions {
    private unowned let services: AppServices

    init(services: AppServices) {
        self.services = services
    }

    func allOff() async throws {
        try await services.hue.allOff()
    }

    func activateScene(named name: String, room: String?) async throws {
        let hue = services.hue
        var candidates = hue.scenes.filter { $0.name.matchKey == name.matchKey }
        if let room {
            guard let roomMatch = hue.rooms.first(where: { $0.name.matchKey == room.matchKey }) else {
                throw HouseActionError.roomNotFound(room)
            }
            candidates = candidates.filter { $0.roomId == roomMatch.id }
        }
        guard let scene = candidates.first else { throw HouseActionError.sceneNotFound(name) }
        guard candidates.count == 1 else { throw HouseActionError.ambiguousScene(name) }
        try await hue.activateScene(scene.id)
    }

    func setRoom(named name: String, on: Bool?, brightness: Int?) async throws {
        let hue = services.hue
        guard let room = hue.rooms.first(where: { $0.name.matchKey == name.matchKey }) else {
            throw HouseActionError.roomNotFound(name)
        }
        guard on != nil || brightness != nil else { throw HouseActionError.nothingToChange }
        let patch = LightPatch(on: on ?? true, brightness: on == false ? nil : brightness.map { min(100, max(1, $0)) })
        try await hue.setRoom(room.id, patch)
    }

    func music(_ action: MusicAction) async throws {
        let music = services.music
        try MusicCommandRules.check(action, authorization: music.authorization, hasQueue: music.nowPlaying != nil)
        await music.perform(action)
    }

    func activateMode(_ mode: HouseMode) async throws {
        try await services.modes.activate(mode)
    }

    func deactivateMode(_ mode: HouseMode) async throws {
        try await services.modes.deactivate(mode)
    }
}
