import Foundation

/// Ce que la cheminée demande à une lampe.
enum FireplaceLightAction: Hashable, Sendable {
    /// Effet dynamique du pont (CLIP v2 `effects`), après réglage de la luminosité.
    case effect(LightEffect, LightPatch)
    /// Blanc très chaud tamisé, pour les lampes sans effet.
    case warm(LightPatch)

    var patch: LightPatch {
        switch self {
        case .effect(_, let patch), .warm(let patch): patch
        }
    }
}

struct FireplaceStep: Hashable, Sendable {
    var lightId: Light.ID
    var action: FireplaceLightAction
}

struct FireplacePlan: Hashable, Sendable {
    var roomId: Room.ID
    var roomName: String
    var steps: [FireplaceStep]

    var lightIds: [Light.ID] { steps.map(\.lightId) }
    var effectLightIds: [Light.ID] {
        steps.compactMap { if case .effect = $0.action { $0.lightId } else { nil } }
    }
}

/// Fin de la cheminée : remettre les lampes d'avant, ou seulement couper les effets.
enum FireplaceExit: Equatable, Sendable {
    case restore
    /// Un autre mode prend les lampes (Bonne nuit les éteint, le départ a déjà tout éteint) :
    /// rallumer l'ambiance d'avant le contredirait.
    case release
}

enum FireplaceRules {
    /// 2200 K : le blanc le plus chaud des ampoules d'ambiance blanche.
    static let warmMirek = 454
    /// Orange braise pour une lampe couleur sans température de blanc.
    static let warmHex = "#FF8A2B"
    /// Fondu d'entrée, assez lent pour ne pas éblouir.
    static let transitionMs = 2_000

    /// Pièce choisie si elle existe encore, sinon le salon, sinon la première pièce.
    static func room(preferredId: Room.ID?, rooms: [Room]) -> Room? {
        if let preferredId, let room = rooms.first(where: { $0.id == preferredId }) { return room }
        return rooms.first { $0.name.matchKey == "salon" } ?? rooms.first
    }

    /// Lampes de la pièce, prise du chargeur exclue (décision 004), ainsi que les lampes injoignables
    /// et les prises sans variateur : allumer une prise inconnue peut démarrer n'importe quel appareil.
    static func plan(room: Room, lights: [Light], chargerId: Light.ID?, brightness: Int) -> FireplacePlan {
        let level = min(100, max(1, brightness))
        let steps = lights
            .filter { $0.roomId == room.id && $0.id != chargerId && $0.isReachable }
            .filter { $0.supportsDimming || $0.supportsColor || $0.supportsTemperature }
            .map { FireplaceStep(lightId: $0.id, action: action(for: $0, brightness: level)) }
        return FireplacePlan(roomId: room.id, roomName: room.name, steps: steps)
    }

    static func action(for light: Light, brightness: Int) -> FireplaceLightAction {
        var patch = LightPatch(on: true, transitionMs: transitionMs)
        if light.supportsDimming { patch.brightness = brightness }
        if let effect = [LightEffect.fire, .candle].first(where: light.effects.contains) {
            return .effect(effect, patch)
        }
        if light.supportsTemperature {
            patch.mirek = warmMirek
        } else if light.supportsColor {
            patch.colorHex = warmHex
        }
        return .warm(patch)
    }

    /// Écran qui remplace la cheminée et voile noir d'absence, lus au moment où elle se ferme.
    static func exit(nextScreen: Screen?, isBlackout: Bool, isGoodNight: Bool) -> FireplaceExit {
        if isBlackout || isGoodNight || nextScreen == .goodNight { return .release }
        return .restore
    }

    /// Résumé affiché sur l'écran de la cheminée.
    static func summary(_ plan: FireplacePlan) -> String {
        let effects = plan.effectLightIds.count
        let warm = plan.steps.count - effects
        var parts: [String] = []
        if effects > 0 { parts.append(effects == 1 ? "1 lampe en flammes" : "\(effects) lampes en flammes") }
        if warm > 0 { parts.append(warm == 1 ? "1 lampe en blanc chaud" : "\(warm) lampes en blanc chaud") }
        return "\(plan.roomName) : \(parts.joined(separator: ", "))"
    }
}
