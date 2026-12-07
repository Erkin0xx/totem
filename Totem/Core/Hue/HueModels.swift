import Foundation

enum HueLimits {
    static let mirekMin = 153
    static let mirekMax = 500
}

enum LightEffect: String, Codable, Sendable, CaseIterable {
    case candle, fire, sparkle, sunrise, sunset

    /// Lever et coucher de soleil passent par `timed_effects`, les autres par `effects`.
    var isTimed: Bool { self == .sunrise || self == .sunset }

    var label: String {
        switch self {
        case .candle: "Bougie"
        case .fire: "Feu"
        case .sparkle: "Scintillement"
        case .sunrise: "Lever de soleil"
        case .sunset: "Coucher de soleil"
        }
    }
}

struct Light: Identifiable, Hashable, Sendable, Codable {
    var id: String
    var name: String
    var roomId: String?
    var roomName: String?
    var isOn: Bool
    /// 1 à 100, conservée quand la lampe est éteinte.
    var brightness: Int
    /// Approximation sRGB `#RRGGBB` de l'état réel.
    var colorHex: String?
    var mirek: Int?
    var supportsColor: Bool
    var supportsTemperature: Bool
    var supportsDimming: Bool = true
    var isReachable: Bool
    var effects: [LightEffect] = []
    /// Effet en cours d'après le pont, nil sinon.
    var activeEffect: LightEffect?
}

struct Room: Identifiable, Hashable, Sendable, Codable {
    var id: String
    var name: String
    var groupedLightId: String?
}

struct Zone: Identifiable, Hashable, Sendable, Codable {
    var id: String
    var name: String
    var groupedLightId: String?
    var lightIds: [String]
}

struct HueScene: Identifiable, Hashable, Sendable, Codable {
    var id: String
    var name: String
    var roomId: String?
    var roomName: String?
}

/// Modification demandée sur une lampe ou un groupe. Tout est optionnel.
struct LightPatch: Hashable, Sendable, Codable {
    var on: Bool?
    var brightness: Int?
    var colorHex: String?
    var mirek: Int?
    var transitionMs: Int?

    init(on: Bool? = nil, brightness: Int? = nil, colorHex: String? = nil, mirek: Int? = nil, transitionMs: Int? = nil) {
        self.on = on
        self.brightness = brightness
        self.colorHex = colorHex
        self.mirek = mirek
        self.transitionMs = transitionMs
    }

    /// Un patch sans aucun changement réel (seulement `transitionMs`) est refusé.
    var isEmpty: Bool { on == nil && brightness == nil && colorHex == nil && mirek == nil }
}

struct LightState: Hashable, Sendable, Codable {
    var lightId: String
    var isOn: Bool
    var brightness: Int
    var colorHex: String?
    var mirek: Int?
    /// Effet en cours au moment de l'instantané (bougie, feu...).
    var activeEffect: LightEffect? = nil
}

extension LightState {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lightId = try c.decode(String.self, forKey: .lightId)
        isOn = c.value(.isOn, default: false)
        brightness = c.value(.brightness, default: 0)
        colorHex = c.value(.colorHex, default: nil)
        mirek = c.value(.mirek, default: nil)
        activeEffect = c.value(.activeEffect, default: nil)
    }
}

/// État de plusieurs lampes, pris avant un mode (cinéma, Bonne nuit) pour le restaurer ensuite.
struct LightSnapshot: Hashable, Sendable, Codable {
    var takenAt: Date
    var states: [LightState]
}

/// Position d'une lampe sur le plan, en mètres depuis le coin de l'entrée.
struct LampPosition: Identifiable, Hashable, Sendable, Codable {
    var hueId: String
    var name: String
    var room: String
    var x: Double
    var y: Double

    var id: String { hueId }
}

enum HueConnection: Equatable, Sendable {
    case notConfigured
    case connecting
    case connected
    case unreachable(String)
}

struct BridgeCandidate: Identifiable, Hashable, Sendable {
    var id: String
    var host: String
    var name: String
}

enum HueError: LocalizedError, Equatable {
    case notConnected
    case lightNotFound
    case sceneNotFound
    case roomNotFound
    case colorUnsupported
    case temperatureUnsupported
    case nothingToChange
    case unavailable
    case lightDidNotRespond(String?)
    case lightsDidNotRespond
    case sceneFailed
    case pairingButtonNotPressed
    case certificateMismatch
    case effectUnsupported
    case invalidHost
    case bridgeUnreachable
    case keyRejected
    case pairingFailed(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: "Hue n'est pas encore relié."
        case .lightNotFound: "Lampe introuvable."
        case .sceneNotFound: "Scène introuvable."
        case .roomNotFound: "Pièce introuvable."
        case .colorUnsupported: "Cette lampe ne gère pas la couleur."
        case .temperatureUnsupported: "Cette lampe ne gère pas la température de blanc."
        case .nothingToChange: "Aucun changement demandé."
        case .unavailable: "Hue est indisponible pour le moment."
        case .lightDidNotRespond(let name): "\(name ?? "La lampe") n'a pas répondu."
        case .lightsDidNotRespond: "Les lampes n'ont pas répondu."
        case .sceneFailed: "La scène n'a pas pu être lancée."
        case .pairingButtonNotPressed: "Appuie sur le bouton du pont Hue, puis réessaie."
        case .certificateMismatch: "Le certificat du pont a changé. Réappaire le pont."
        case .effectUnsupported: "Cette lampe ne propose pas cet effet."
        case .invalidHost: "Adresse du pont illisible. Exemple : 192.168.1.20."
        case .bridgeUnreachable: "Le pont Hue ne répond pas à cette adresse."
        case .keyRejected: "Le pont refuse la clé de Totem. Réappaire le pont."
        case .pairingFailed(let detail): "Appairage refusé par le pont : \(detail)"
        }
    }
}
