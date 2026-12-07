import Foundation

enum NtfyPriority: Int, Codable, Sendable {
    case min = 1, low, normal, high, urgent
}

struct NtfyAction: Hashable, Sendable {
    enum Kind: String, Sendable { case view, http }

    var kind: Kind
    var label: String
    var url: URL
    var clear: Bool = true
}

struct NtfyMessage: Hashable, Sendable {
    var title: String
    var body: String
    var priority: NtfyPriority = .normal
    var tags: [String] = []
    var click: URL?
    var actions: [NtfyAction] = []
}

struct WazeDestination: Identifiable, Hashable, Sendable, Codable {
    var id: UUID = UUID()
    var name: String
    var coordinates: Coordinates
}

struct ScreensSettings: Codable, Equatable, Sendable {
    /// Minutes sans interaction avant la Veille. 0 : jamais.
    var standbyAfterMinutes: Int = 5
    var guestWifiSSID: String = ""
    var guestSceneIds: [String] = []
    var goodNightBedsideLightId: String?
    var wazeDestinations: [WazeDestination] = []

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        standbyAfterMinutes = c.value(.standbyAfterMinutes, default: 5)
        guestWifiSSID = c.value(.guestWifiSSID, default: "")
        guestSceneIds = c.value(.guestSceneIds, default: [])
        goodNightBedsideLightId = c.value(.goodNightBedsideLightId, default: nil)
        wazeDestinations = c.value(.wazeDestinations, default: [])
    }
}
