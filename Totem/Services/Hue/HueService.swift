import Foundation

@MainActor
protocol HueService: TotemService {
    var connection: HueConnection { get }
    var lights: [Light] { get }
    var rooms: [Room] { get }
    var zones: [Zone] { get }
    var scenes: [HueScene] { get }
    /// Dernière erreur à afficher, effacée après quelques secondes.
    var lastError: String? { get }
    /// Prise qui alimente le chargeur de l'iPad : jamais coupée par une commande de pièce ou « Tout éteindre ».
    var chargerPlugId: Light.ID? { get }

    func start() async
    func stop()

    func setLight(_ id: Light.ID, _ patch: LightPatch) async throws
    func setRoom(_ id: Room.ID, _ patch: LightPatch) async throws
    func allOff() async throws
    func activateScene(_ id: HueScene.ID) async throws
    func playEffect(_ effect: LightEffect, on lightId: Light.ID) async throws
    /// Arrête l'effet en cours sur la lampe.
    func stopEffect(on lightId: Light.ID) async throws
    /// Clignotement bref (alerte Hue), pour la fin d'un minuteur.
    func blink(_ lightId: Light.ID) async throws

    func snapshot(_ lightIds: [Light.ID]) -> LightSnapshot
    func restore(_ snapshot: LightSnapshot) async throws

    func discoverBridges() async -> [BridgeCandidate]
    func pair(host: String) async throws
    func unpair()
}

extension HueService {
    func lights(in roomId: Room.ID) -> [Light] {
        lights.filter { $0.roomId == roomId }
    }

    func light(_ id: Light.ID) -> Light? {
        lights.first { $0.id == id }
    }

    /// La prise du chargeur ne compte pas : elle reste allumée quand on éteint la pièce.
    func isRoomOn(_ roomId: Room.ID) -> Bool {
        lights(in: roomId).contains { $0.isOn && $0.id != chargerPlugId }
    }

    /// Vrai s'il reste quelque chose à éteindre, prise du chargeur exclue.
    var hasLightsToTurnOff: Bool {
        lights.contains { $0.isOn && $0.id != chargerPlugId }
    }

    func room(_ id: Room.ID) -> Room? {
        rooms.first { $0.id == id }
    }
}
