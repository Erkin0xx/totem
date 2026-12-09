import Foundation

/// Scènes lancées d'un geste (modes de l'accueil, scènes du Plan) et leur marque (`HomeModeMark`), une par pièce.
/// Le pont ne dit pas quelle scène est active : la marque est posée tout de suite, puis, une fois la scène passée
/// par la file des commandes Hue (elle peut attendre plus de 2 s derrière d'autres gestes), effacée si elle a échoué
/// ou a été remplacée dans la file, sinon l'état des lampes est relevé quand la scène est installée.
/// Chaque page a son lanceur : une scène lancée de l'accueil n'est pas marquée sur le Plan, et inversement.
@MainActor
@Observable
final class SceneLauncher {
    private(set) var marks: [String: HomeModeMark] = [:]
    /// Compte les lancements par pièce : seul le dernier relève l'état ou efface la marque.
    @ObservationIgnored private var launches: [String: Int] = [:]

    func isActive(_ scene: HueScene, lights: [Light], chargerId: Light.ID?) -> Bool {
        HomeModeRules.isActive(marks[Self.key(scene.roomId)], sceneId: scene.id, lights: lights, chargerId: chargerId)
    }

    /// Rend la tâche qui suit la scène jusqu'à sa marque définitive, pour les tests ; les vues l'ignorent.
    @discardableResult
    func activate(_ scene: HueScene, hue: any HueService, clock: any AppClock) -> Task<Void, Never> {
        let key = Self.key(scene.roomId)
        let launch = (launches[key] ?? 0) + 1
        launches[key] = launch
        marks[key] = HomeModeMark(sceneId: scene.id, roomId: scene.roomId, states: nil)
        let outcome = SceneOutcome()
        let command = hue.perform("Scène \(scene.name)") {
            do {
                outcome.sent = try await hue.activateScene(scene.id)
            } catch {
                outcome.sent = false
                throw error
            }
        }
        return Task {
            await command.value
            guard launches[key] == launch else { return }
            guard outcome.sent else {
                marks[key] = nil
                return
            }
            try? await clock.sleep(for: HomeModeRules.settleDelay)
            guard launches[key] == launch, let current = marks[key], current.states == nil else { return }
            let settled = HomeModeRules.settled(current, lights: hue.lights, chargerId: hue.chargerPlugId)
            // Rien d'allumé une fois la scène posée (un geste plus récent a tout éteint) : pas de scène à marquer.
            marks[key] = settled.states?.values.contains(where: \.isOn) == true ? settled : nil
        }
    }

    private static func key(_ roomId: Room.ID?) -> String {
        roomId ?? ""
    }
}

@MainActor
private final class SceneOutcome {
    var sent = false
}
