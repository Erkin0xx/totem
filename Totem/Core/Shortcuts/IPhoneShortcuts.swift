import Foundation

/// Raccourci iPhone proposé par Totem : nom, courte description et, une fois saisi dans les Réglages,
/// son lien de partage iCloud (décision 025).
struct IPhoneShortcut: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    let summary: String
    var link: URL?
}

/// Liste fixe des raccourcis décrits dans `docs/raccourcis.md`, dans l'ordre d'affichage. Les identifiants
/// servent de clés aux liens enregistrés : ne pas les renommer.
enum ShortcutCatalog {
    /// Raccourci des réveils de demain (décision 026), ouvert par la notification de la PWA.
    static let wakeAlarmsID = "reveils-demain"
    static let wakeAlarmsName = "Réveils de demain"
    static let allOffID = "eteindre"

    static let all: [IPhoneShortcut] = [
        IPhoneShortcut(id: "arrivee", name: "Totem Arrivée",
                       summary: "Prévient Totem de ton arrivée. À lancer par l'automatisation Wi-Fi « Rejoint »."),
        IPhoneShortcut(id: "depart", name: "Totem Départ",
                       summary: "Prévient Totem de ton départ. À lancer par l'automatisation « Départ » de la maison."),
        IPhoneShortcut(id: allOffID, name: ScreensSettings.defaultAllOffShortcutName,
                       summary: "Éteint toute la maison après confirmation. Ouvert par la notification des lampes oubliées."),
        IPhoneShortcut(id: "mot", name: "Mot pour Totem",
                       summary: "Affiche un mot signé sur l'accueil pendant 24 h."),
        IPhoneShortcut(id: "courses", name: "Ajouter aux courses",
                       summary: "Ajoute un article à la liste de courses."),
        IPhoneShortcut(id: wakeAlarmsID, name: wakeAlarmsName,
                       summary: "Active les alarmes « Totem » cochées sur l'iPad et coupe les autres. Ouvert par la notification des réveils, et à 22 h 30."),
    ]

    /// Le catalogue avec les liens enregistrés et le nom réglé du raccourci « Éteindre » (Réglages,
    /// Notifications iPhone), celui que la notification des lampes oubliées ouvre.
    static func resolved(_ settings: ShortcutSettings,
                         allOffName: String = ScreensSettings.defaultAllOffShortcutName) -> [IPhoneShortcut] {
        all.map { shortcut in
            var copy = shortcut
            copy.link = settings.link(for: shortcut.id)
            if shortcut.id == allOffID, let name = allOffName.nonEmptyTrimmed { copy.name = name }
            return copy
        }
    }

    static func resolved(_ settings: TotemSettings) -> [IPhoneShortcut] {
        resolved(settings.shortcuts, allOffName: settings.screens.allOffShortcutName)
    }
}

/// Validation d'un lien de partage iCloud de Raccourcis (`https://www.icloud.com/shortcuts/<identifiant>`).
enum ShortcutLinkRules {
    enum Outcome: Equatable {
        /// Champ vide : le lien est retiré.
        case empty
        /// Lien reconnu, ramené à sa forme canonique.
        case valid(URL)
        case invalid
    }

    static let example = "https://www.icloud.com/shortcuts/..."
    static let invalidMessage = "Lien non enregistré : il doit commencer par https://www.icloud.com/shortcuts/ (Raccourcis, Partager, Copier le lien iCloud)."

    private static let hosts: Set<String> = ["icloud.com", "www.icloud.com"]

    /// Accepte le lien copié depuis Raccourcis, avec ou sans `https://` et `www.`, un `/` final, une
    /// requête ou un fragment (retirés). Tout autre hôte ou chemin est refusé : le lien finit dans un QR
    /// code et dans la PWA, il ne doit mener qu'à la page d'import d'Apple.
    static func parse(_ text: String) -> Outcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard !trimmed.contains(where: \.isWhitespace) else { return .invalid }
        let withScheme = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let components = URLComponents(string: withScheme),
              let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = components.host?.lowercased(), hosts.contains(host),
              components.user == nil, components.password == nil, components.port == nil else { return .invalid }
        var path = components.path
        if path.hasSuffix("/") { path.removeLast() }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].isEmpty, parts[1].lowercased() == "shortcuts",
              isIdentifier(parts[2]) else { return .invalid }
        guard let url = URL(string: "https://www.icloud.com/shortcuts/\(parts[2])") else { return .invalid }
        return .valid(url)
    }

    static func validLink(_ text: String) -> URL? {
        if case .valid(let url) = parse(text) { return url }
        return nil
    }

    /// Identifiant de partage : 32 chiffres hexadécimaux en pratique, on tolère 16 à 64 caractères alphanumériques.
    private static func isIdentifier(_ text: Substring) -> Bool {
        (16...64).contains(text.count) && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
}

/// Liens de partage saisis sur l'iPad, par identifiant du catalogue. Pas des secrets (décision 025) : réglages
/// locaux, pas le trousseau. Un lien illisible au décodage est écarté.
struct ShortcutSettings: Codable, Equatable, Sendable {
    private(set) var links: [String: String] = [:]

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let stored: [String: String] = c.value(.links, default: [:])
        links = stored.compactMapValues { ShortcutLinkRules.validLink($0)?.absoluteString }
    }

    func link(for id: String) -> URL? {
        links[id].flatMap(ShortcutLinkRules.validLink)
    }

    /// Enregistre le lien s'il est valide, le retire sinon (champ vide ou lien refusé) : le QR code et la PWA
    /// ne montrent jamais un ancien lien que le champ ne montre plus.
    @discardableResult
    mutating func setLink(_ text: String, for id: String) -> ShortcutLinkRules.Outcome {
        let outcome = ShortcutLinkRules.parse(text)
        if case .valid(let url) = outcome {
            links[id] = url.absoluteString
        } else {
            links.removeValue(forKey: id)
        }
        return outcome
    }
}

/// Message Web Push qui dépose la liste des raccourcis dans la PWA de l'iPhone (décision 025).
enum ShortcutPushRules {
    static let tag = "raccourcis"
    static let title = "Raccourcis Totem"

    /// Toujours un message : une liste vide retire les raccourcis de la PWA.
    static func message(for shortcuts: [IPhoneShortcut]) -> PushMessage {
        let items = shortcuts.compactMap { shortcut in
            shortcut.link.map { PushShortcut(name: shortcut.name, url: $0, summary: shortcut.summary) }
        }
        let body = switch items.count {
        case 0: "Liste des raccourcis vidée."
        case 1: "1 raccourci à ajouter. Touche pour les ajouter."
        default: "\(items.count) raccourcis à ajouter. Touche pour les ajouter."
        }
        return PushMessage(title: title, body: body, tag: tag, shortcuts: items)
    }
}
