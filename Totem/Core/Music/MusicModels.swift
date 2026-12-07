import UIKit

enum MusicAuthorization: Sendable, Equatable {
    case notDetermined, denied, restricted, authorized
}

struct NowPlaying: Equatable, Sendable {
    var title: String
    var artist: String?
    var album: String?
    var artwork: UIImage?
    var duration: TimeInterval?
    var position: TimeInterval?
    /// Teinte du visuel de repli quand la pochette manque (`#RRGGBB`).
    var colorHex: String? = nil
}

struct Playlist: Identifiable, Hashable, Sendable, Codable {
    var id: String
    var name: String
    var itemCount: Int?
}
