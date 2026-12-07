import Foundation

enum NtfyPriority: Int, Codable, Sendable {
    case min = 1, low, normal, high, urgent
}

/// Bouton d'action d'une notification ntfy, toujours de type « view » : il ouvre une URL sur
/// l'iPhone et ntfy n'envoie rien lui-même. Volontairement sans type « http », sans en-têtes ni
/// corps : tout ce qu'un bouton transporte passe en clair par ntfy.sh, aucun secret ne doit
/// pouvoir s'y glisser.
struct NtfyAction: Hashable, Sendable {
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
    /// Nom exact du raccourci iPhone ouvert par le bouton « Éteindre » des lampes oubliées.
    var allOffShortcutName: String = ScreensSettings.defaultAllOffShortcutName
    /// Texte libre affiché aux invités (digicode, poubelles, numéro utile).
    var guestInfoText: String = ""
    /// Heure à laquelle le mode Bonne nuit se termine seul.
    var goodNightWakeTime: WallClock = ScreensSettings.defaultWakeTime

    static let defaultAllOffShortcutName = "Totem Éteindre"
    static let defaultWakeTime = WallClock(hour: 7, minute: 0)

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        standbyAfterMinutes = c.value(.standbyAfterMinutes, default: 5)
        guestWifiSSID = c.value(.guestWifiSSID, default: "")
        guestSceneIds = c.value(.guestSceneIds, default: [])
        goodNightBedsideLightId = c.value(.goodNightBedsideLightId, default: nil)
        wazeDestinations = c.value(.wazeDestinations, default: [])
        allOffShortcutName = c.value(.allOffShortcutName, default: Self.defaultAllOffShortcutName)
        guestInfoText = c.value(.guestInfoText, default: "")
        goodNightWakeTime = c.value(.goodNightWakeTime, default: Self.defaultWakeTime)
    }
}
