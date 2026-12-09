import Foundation

/// Bouton général de la carte des lampes : éteindre s'il reste quelque chose d'allumé, sinon allumer.
enum HueAllSwitch: Equatable, Sendable {
    case allOff
    case allOn

    var title: String {
        switch self {
        case .allOff: "Tout éteindre"
        case .allOn: "Tout allumer"
        }
    }

    var accessibilityHint: String {
        switch self {
        case .allOff: "Éteint toutes les lampes, sauf la prise du chargeur"
        case .allOn: "Rallume chaque pièce dans son dernier réglage, sauf la prise du chargeur"
        }
    }
}

/// Règles de la carte des lampes de l'accueil. La prise du chargeur de l'iPad n'est ni une lampe à afficher
/// ni une lampe à commander : seule la règle de charge la pilote (décision 004).
enum HueHomeRules {
    /// Lampes d'une pièce telles que la tuile les montre : sans la prise du chargeur.
    static func shownLights(_ lights: [Light], chargerId: Light.ID?) -> [Light] {
        lights.filter { $0.id != chargerId }
    }

    /// État de la tuile d'une pièce. Une pièce qui ne contient que la prise du chargeur se lit éteinte.
    static func tileState(_ lights: [Light], chargerId: Light.ID?) -> LampTileState {
        let shown = shownLights(lights, chargerId: chargerId)
        guard shown.isEmpty || shown.contains(where: \.isReachable) else { return .unreachable }
        let lit = shown.filter(\.isOn).count
        if lit == 0 { return .off }
        return lit == shown.count ? .on : .partial(lit: lit, total: shown.count)
    }

    /// Ce que fait le bouton général ; nil s'il n'y a rien à commander (« Tout allumer » qui n'allumerait aucune
    /// pièce ne s'affiche pas).
    static func allSwitch(lights: [Light], rooms: [Room], chargerId: Light.ID?) -> HueAllSwitch? {
        if shownLights(lights, chargerId: chargerId).contains(where: \.isOn) { return .allOff }
        return roomsToTurnOn(rooms: rooms, lights: lights, chargerId: chargerId).isEmpty ? nil : .allOn
    }

    /// Pièces que « Tout allumer » commande : celles qui ont au moins une lampe joignable hors prise du chargeur.
    /// Les lampes hors pièce restent éteintes : rien ne dit où elles sont.
    static func roomsToTurnOn(rooms: [Room], lights: [Light], chargerId: Light.ID?) -> [Room.ID] {
        rooms.filter { room in
            lights.contains { $0.roomId == room.id && $0.id != chargerId && $0.isReachable && !$0.isOn }
        }
        .map(\.id)
    }

    /// Plan de « Tout allumer » : par pièce (une commande de groupe chacune) ou lampe par lampe, selon ce qui
    /// arrive le plus tôt à la cadence du pont. À égalité, le moins de requêtes. Une pièce sans groupe annoncé ou
    /// qui tient la prise du chargeur part toujours lampe par lampe : son groupe basculerait la prise.
    static func allOnPlan(rooms: [Room], lights: [Light], chargerId: Light.ID?) -> HueOnPlan {
        let roomIds = roomsToTurnOn(rooms: rooms, lights: lights, chargerId: chargerId)
        func lamps(in ids: Set<Room.ID>) -> [Light.ID] {
            lights.filter { $0.roomId.map(ids.contains) == true && $0.id != chargerId && $0.isReachable && !$0.isOn }
                .map(\.id)
        }
        let grouped = roomIds.filter { id in
            rooms.first { $0.id == id }?.groupedLightId != nil
                && !lights.contains { $0.roomId == id && $0.id == chargerId }
        }
        let byRoom = HueOnPlan(roomIds: grouped, lightIds: lamps(in: Set(roomIds).subtracting(grouped)))
        let byLight = HueOnPlan(lightIds: lamps(in: Set(roomIds)))
        let gap = byLight.duration - byRoom.duration
        if gap < -1e-9 { return byLight }
        if abs(gap) <= 1e-9, byLight.requestCount < byRoom.requestCount { return byLight }
        return byRoom
    }

    /// Ce que fait un toucher sur la tuile : allumer si rien n'est allumé (prise du chargeur exclue), sinon éteindre.
    static func togglePatch(roomLights: [Light], chargerId: Light.ID?) -> LightPatch {
        let isOn = shownLights(roomLights, chargerId: chargerId).contains(where: \.isOn)
        return LightPatch(on: !isOn)
    }
}

/// Commandes de « Tout allumer » : des pièces par leur groupe, ou des lampes une à une. Jamais les deux.
struct HueOnPlan: Equatable, Sendable {
    var roomIds: [Room.ID] = []
    var lightIds: [Light.ID] = []

    /// Temps entre la première et la dernière commande, à la cadence de chaque file.
    var duration: TimeInterval {
        let roomTime = Double(max(0, roomIds.count - 1)) * HueCadence.group
        let lightTime = Double(max(0, lightIds.count - 1)) * HueCadence.light
        return max(roomTime, lightTime)
    }

    var requestCount: Int { roomIds.count + lightIds.count }
}

/// Bouton général pendant sa commande. La réponse optimiste retourne le libellé aussitôt (« Tout éteindre »
/// devient « Tout allumer ») : sans ce verrou, un double toucher rallumerait toute la maison. Le bouton reste
/// grisé jusqu'à la fin de la commande et garde son libellé au moins `hold`.
@MainActor
@Observable
final class HueAllSwitchGuard {
    static let hold: TimeInterval = 1.5

    private(set) var held: HueAllSwitch?

    var isBusy: Bool { held != nil }

    func shown(_ computed: HueAllSwitch?) -> HueAllSwitch? {
        held ?? computed
    }

    /// Lance la commande si aucune n'est en cours ; un second toucher pendant ce temps est ignoré.
    func run(_ action: HueAllSwitch, clock: any AppClock, _ command: @MainActor () async -> Void) async {
        guard held == nil else { return }
        held = action
        let start = clock.now
        await command()
        let remaining = Self.hold - clock.now.timeIntervalSince(start)
        if remaining > 0 {
            do {
                try await clock.sleep(for: .milliseconds(Int64(remaining * 1000)))
            } catch {
                // Vue fermée pendant l'attente : le verrou tombe quand même.
            }
        }
        held = nil
    }
}

/// Message court affiché quand une commande Hue échoue. Les erreurs déjà formulées par le service passent telles
/// quelles ; une annulation (geste remplacé par un autre, retour au premier plan) ne dit rien.
enum HueFailure {
    static func message(for error: any Error) -> String? {
        switch error {
        case is CancellationError:
            return nil
        case let error as HueError:
            return error.localizedDescription
        case let error as HueRequestError where error.isUnauthorized:
            return HueError.keyRejected.localizedDescription
        case HTTPError.offline, HTTPError.timeout:
            return "Le pont Hue ne répond pas."
        default:
            return "La commande Hue a échoué."
        }
    }
}
