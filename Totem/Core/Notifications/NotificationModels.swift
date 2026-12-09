import Foundation

enum PushPriority: Int, Codable, Sendable {
    case min = 1, low, normal, high, urgent
}

/// Rôle d'un bouton, pour le canal qui sait l'exécuter lui-même. La PWA appelle la RPC
/// `request_all_off` pour `.allOff` si elle a ses réglages Supabase ; ntfy l'ignore et ouvre l'URL.
enum PushActionKind: String, Codable, Sendable {
    case allOff = "all-off"
}

/// Bouton d'une notification : il ouvre une URL sur l'iPhone. Volontairement sans en-têtes ni
/// corps : un bouton ntfy passe en clair par ntfy.sh, aucun secret ne doit pouvoir s'y glisser.
struct PushAction: Hashable, Sendable {
    var label: String
    var url: URL
    var clear: Bool = true
    var kind: PushActionKind?
}

/// Message vers l'iPhone, commun aux canaux PWA (Web Push) et ntfy.
struct PushMessage: Hashable, Sendable {
    var title: String
    var body: String
    var priority: PushPriority = .normal
    var tags: [String] = []
    var click: URL?
    var actions: [PushAction] = []
    /// Regroupe les notifications d'un même sujet sur l'iPhone : la plus récente remplace la
    /// précédente. Sert aussi d'en-tête `Topic` Web Push s'il en respecte le format.
    var tag: String?
    /// Liste des raccourcis à ajouter, que la PWA garde et affiche (décision 025). `nil` pour un message
    /// ordinaire ; une liste vide retire les raccourcis de la PWA. Ignorée par ntfy.
    var shortcuts: [PushShortcut]?
}

/// Raccourci iPhone transmis à la PWA : un lien de partage iCloud, jamais de jeton.
struct PushShortcut: Hashable, Sendable {
    var name: String
    var url: URL
    var summary: String
}

/// Canal des notifications iPhone (décision 008) : la PWA par défaut, ntfy en secours.
enum PushChannel: String, Codable, Sendable, CaseIterable, Identifiable {
    case pwa, ntfy

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pwa: "PWA (Web Push)"
        case .ntfy: "ntfy (secours)"
        }
    }
}

struct NotificationSettings: Codable, Equatable, Sendable {
    var channel: PushChannel = .pwa

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        channel = c.value(.channel, default: .pwa)
    }
}

struct WazeDestination: Identifiable, Hashable, Sendable, Codable {
    var id: UUID = UUID()
    var name: String
    var coordinates: Coordinates
}

struct ScreensSettings: Codable, Equatable, Sendable {
    /// Minutes sans interaction avant le retour à l'accueil. 0 : jamais.
    var homeReturnAfterMinutes: Int = HomeReturnRules.defaultMinutes
    /// Secondes sans toucher avant que le dock du bas se cache (`DockRules.hideChoices`).
    var dockHideAfterSeconds: Int = DockRules.defaultHideSeconds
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
        // Ancienne clé de la Veille, retirée : son délai devient celui du retour à l'accueil.
        let legacy = try? decoder.container(keyedBy: LegacyKeys.self)
        let legacyMinutes = legacy?.value(.standbyAfterMinutes, default: HomeReturnRules.defaultMinutes)
        homeReturnAfterMinutes = c.value(.homeReturnAfterMinutes, default: legacyMinutes ?? HomeReturnRules.defaultMinutes)
        dockHideAfterSeconds = c.value(.dockHideAfterSeconds, default: DockRules.defaultHideSeconds)
        guestWifiSSID = c.value(.guestWifiSSID, default: "")
        guestSceneIds = c.value(.guestSceneIds, default: [])
        goodNightBedsideLightId = c.value(.goodNightBedsideLightId, default: nil)
        wazeDestinations = c.value(.wazeDestinations, default: [])
        allOffShortcutName = c.value(.allOffShortcutName, default: Self.defaultAllOffShortcutName)
        guestInfoText = c.value(.guestInfoText, default: "")
        goodNightWakeTime = c.value(.goodNightWakeTime, default: Self.defaultWakeTime)
    }

    private enum LegacyKeys: String, CodingKey {
        case standbyAfterMinutes
    }
}
