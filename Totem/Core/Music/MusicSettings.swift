import Foundation

struct MusicSettings: Codable, Equatable, Sendable {
    /// Nom du Mac tel qu'il apparaît en AirPlay.
    var airplayReceiverName: String = ""
    var favoritePlaylistIds: [String] = []
    /// Scène Hue lancée par le mode cinéma.
    var cinemaSceneId: String?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        airplayReceiverName = c.value(.airplayReceiverName, default: "")
        favoritePlaylistIds = c.value(.favoritePlaylistIds, default: [])
        cinemaSceneId = c.value(.cinemaSceneId, default: nil)
    }
}
