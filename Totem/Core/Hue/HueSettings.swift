import Foundation

struct HueSettings: Codable, Equatable, Sendable {
    var bridgeHost: String?
    var bridgeId: String?
    /// Lampe de la cuisine qui clignote à la fin d'un minuteur.
    var kitchenLightId: String?
    /// Prise Hue qui alimente le chargeur de l'iPad.
    var chargerPlugId: String?
    /// Pièces affichées sur l'accueil, dans l'ordre. Vide : toutes.
    var homeRoomIds: [String] = []
    /// Scènes mises en avant sur l'accueil.
    var homeSceneIds: [String] = []

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bridgeHost = c.value(.bridgeHost, default: nil)
        bridgeId = c.value(.bridgeId, default: nil)
        kitchenLightId = c.value(.kitchenLightId, default: nil)
        chargerPlugId = c.value(.chargerPlugId, default: nil)
        homeRoomIds = c.value(.homeRoomIds, default: [])
        homeSceneIds = c.value(.homeSceneIds, default: [])
    }
}
