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
    /// Rallume chaque pièce qui a une lampe éteinte, sans la prise du chargeur.
    func allOn() async throws
    /// Faux si la scène a été remplacée dans la file avant de partir par autre chose (autre scène de la pièce, pièce
    /// éteinte entre-temps) : rien n'est parti, mais ce n'est pas un échec à signaler. La même scène relancée
    /// d'ailleurs avant son départ compte comme partie pour ses deux lanceurs.
    @discardableResult
    func activateScene(_ id: HueScene.ID) async throws -> Bool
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

    /// Affiche l'échec d'une commande lancée d'un geste dans `lastError` pendant quelques secondes. Le même
    /// message déjà affiché (le service l'a signalé lui-même avant de lever l'erreur) n'est pas relancé.
    func reportFailure(_ error: any Error)
}

extension HueService {
    func reportFailure(_ error: any Error) {}

    /// Lance une commande depuis un geste. Un échec part au journal et s'affiche dans la carte : jamais avalé.
    @discardableResult
    func perform(_ what: String, _ command: @escaping @MainActor () async throws -> Void) -> Task<Void, Never> {
        Task {
            do {
                try await command()
            } catch is CancellationError {
            } catch {
                Log.hue.error("\(what, privacy: .public) en échec : \(error.localizedDescription, privacy: .public)")
                reportFailure(error)
            }
        }
    }

    /// « Tout allumer » : chaque pièce qui a une lampe éteinte se rallume dans son dernier réglage, sans la prise
    /// du chargeur, par son groupe ou lampe par lampe si c'est plus court (`HueHomeRules.allOnPlan`). Toutes les
    /// commandes sont posées d'un coup : l'état optimiste allume les tuiles aussitôt, le pont suit à sa cadence.
    func allOn() async throws {
        let plan = HueHomeRules.allOnPlan(rooms: rooms, lights: lights, chargerId: chargerPlugId)
        let on = LightPatch(on: true)
        let tasks = plan.roomIds.map { id in Task { try await self.setRoom(id, on) } }
            + plan.lightIds.map { id in Task { try await self.setLight(id, on) } }
        var failure: (any Error)?
        for task in tasks {
            do {
                try await task.value
            } catch {
                failure = failure ?? error
            }
        }
        if let failure { throw failure }
    }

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

    /// État de la tuile d'une pièce, prise du chargeur exclue.
    func tileState(_ roomId: Room.ID) -> LampTileState {
        HueHomeRules.tileState(lights(in: roomId), chargerId: chargerPlugId)
    }

    /// Commande d'un curseur de luminosité de pièce (accueil, Plan, VoiceOver), lue sur l'état affiché au moment
    /// de l'envoi. La pièce compte comme allumée si une lampe graduable, hors prise du chargeur, l'est : une pièce
    /// où seule une prise est allumée s'allume au curseur, qui sinon n'y réglerait rien.
    func roomBrightnessPatch(_ roomId: Room.ID, level: Int) -> LightPatch {
        let isLit = lights(in: roomId).contains { $0.isOn && $0.supportsDimming && $0.id != chargerPlugId }
        return PlanRules.roomPatch(level: level, isLit: isLit)
    }

    /// Vrai s'il reste quelque chose à éteindre, prise du chargeur exclue.
    var hasLightsToTurnOff: Bool {
        lights.contains { $0.isOn && $0.id != chargerPlugId }
    }

    func room(_ id: Room.ID) -> Room? {
        rooms.first { $0.id == id }
    }
}
