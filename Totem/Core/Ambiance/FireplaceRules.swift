import Foundation

/// Ce que la cheminée demande à une lampe.
enum FireplaceLightAction: Hashable, Sendable, Codable {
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

struct FireplaceStep: Hashable, Sendable, Codable {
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

/// Instantané d'avant la cheminée, gardé sur le disque tant que le feu brûle : si l'app est tuée
/// pendant le feu, l'éclairage d'avant est rendu au démarrage suivant.
struct FireplaceMemory: Codable, Equatable, Sendable {
    var snapshot: LightSnapshot
    var effectLightIds: [Light.ID]
    /// Ce que la cheminée a demandé à chaque lampe, pour reconnaître au démarrage celles qui n'ont pas bougé.
    var steps: [FireplaceStep]
    var savedAt: Date

    init(snapshot: LightSnapshot, effectLightIds: [Light.ID], steps: [FireplaceStep], savedAt: Date) {
        self.snapshot = snapshot
        self.effectLightIds = effectLightIds
        self.steps = steps
        self.savedAt = savedAt
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        snapshot = try c.decode(LightSnapshot.self, forKey: .snapshot)
        effectLightIds = c.value(.effectLightIds, default: [])
        steps = c.value(.steps, default: [])
        savedAt = try c.decode(Date.self, forKey: .savedAt)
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

    /// Écarts tolérés entre la commande et l'état relu sur le pont (arrondis du pont et des conversions).
    static let brightnessTolerance = 3
    static let mirekTolerance = 15

    /// Vrai si la lampe est encore telle que la cheminée l'a laissée. Au démarrage après un arrêt brutal,
    /// seules ces lampes retrouvent l'éclairage d'avant : une lampe réglée depuis à la main ou par un mode
    /// garde son nouvel état.
    static func isStillBurning(_ light: Light, step: FireplaceStep) -> Bool {
        guard light.id == step.lightId, light.isOn else { return false }
        switch step.action {
        case .effect:
            return light.activeEffect == .fire || light.activeEffect == .candle
        case .warm(let patch):
            guard light.activeEffect == nil else { return false }
            if let brightness = patch.brightness, abs(light.brightness - brightness) > brightnessTolerance { return false }
            if let mirek = patch.mirek {
                guard let current = light.mirek, abs(current - mirek) <= mirekTolerance else { return false }
            }
            return true
        }
    }

    /// Instantané réduit aux lampes encore dans l'état de la cheminée.
    static func stillBurning(_ memory: FireplaceMemory, lights: [Light]) -> FireplaceMemory {
        let burning = Set(memory.steps.compactMap { step in
            lights.first { $0.id == step.lightId }.flatMap { isStillBurning($0, step: step) ? step.lightId : nil }
        })
        var result = memory
        result.snapshot.states = memory.snapshot.states.filter { burning.contains($0.lightId) }
        result.effectLightIds = memory.effectLightIds.filter(burning.contains)
        result.steps = memory.steps.filter { burning.contains($0.lightId) }
        return result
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
