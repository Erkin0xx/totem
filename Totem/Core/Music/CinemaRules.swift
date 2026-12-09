import Foundation

enum CinemaModeError: LocalizedError, Equatable {
    case noScene
    /// Fin du film terminée malgré des lampes qui n'ont pas retrouvé leur état d'avant.
    case partialRestore

    var errorDescription: String? {
        switch self {
        case .noScene: "Aucune scène Cinéma. Choisis-en une dans Réglages, Musique et télé."
        case .partialRestore: "Film terminé, mais certaines lampes n'ont pas répondu."
        }
    }
}

enum CinemaRules {
    /// Scène réglée si elle existe encore, sinon une scène nommée « Cinéma » (sans casse ni accents).
    static func scene(in scenes: [HueScene], preferredId: String?) throws -> HueScene {
        if let preferredId, let chosen = scenes.first(where: { $0.id == preferredId }) {
            return chosen
        }
        guard let named = scenes.first(where: { $0.name.matchKey == "cinema" }) else {
            throw CinemaModeError.noScene
        }
        return named
    }

    /// Lampes dont l'état est photographié avant la scène : celles de sa pièce, toutes si la scène n'en a pas.
    static func lightIds(for scene: HueScene, lights: [Light]) -> [Light.ID] {
        guard let roomId = scene.roomId else { return lights.map(\.id) }
        return lights.filter { $0.roomId == roomId }.map(\.id)
    }
}
