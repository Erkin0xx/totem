import Foundation

struct AmbianceSettings: Codable, Equatable, Sendable {
    /// L'accueil réordonne ses cartes selon le moment ; sinon il garde la mise en page de la journée.
    var adaptiveHome = true
    /// Pièce de la cheminée ; nil : le salon, sinon la première pièce.
    var fireplaceRoomId: String?
    /// Luminosité des lampes de la cheminée, 1 à 100.
    var fireplaceBrightness = 45
    /// Notification iPhone une heure avant un coucher de soleil flamboyant.
    var sunsetNotificationEnabled = false

    static let brightnessRange = 10...100

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AmbianceSettings()
        adaptiveHome = c.value(.adaptiveHome, default: defaults.adaptiveHome)
        fireplaceRoomId = c.value(.fireplaceRoomId, default: nil)
        fireplaceBrightness = c.value(.fireplaceBrightness, default: defaults.fireplaceBrightness)
        sunsetNotificationEnabled = c.value(.sunsetNotificationEnabled, default: defaults.sunsetNotificationEnabled)
    }
}
