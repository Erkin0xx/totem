import Foundation

/// Messages vers l'iPhone prêts à envoyer, quel que soit le canal (PWA ou ntfy). Fonctions pures : les automatisations et les écrans les appellent
/// puis passent le résultat à `NotifierService.send`.
enum NotificationMessages {
    /// `shortcuts://run-shortcut?name=<nom>`, nom encodé (espaces, accents).
    static func shortcutURL(named name: String) -> URL? {
        guard let name = name.nonEmptyTrimmed else { return nil }
        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "run-shortcut"
        components.queryItems = [URLQueryItem(name: "name", value: name)]
        return components.url
    }

    /// « Lampes oubliées » : lampes encore allumées après le départ, regroupées par pièce.
    ///
    /// Le bouton « Éteindre » ouvre un raccourci iPhone qui appelle la RPC `request_all_off` avec
    /// son propre jeton ; la PWA peut appeler la RPC elle-même avec le jeton qu'elle garde sur
    /// l'iPhone. Rien de secret ne quitte l'iPad. Pas de `click` : toucher la notification pour la
    /// lire ne doit pas éteindre la maison. Renvoie nil s'il n'y a rien à dire.
    ///
    /// - Parameters:
    ///   - lights: toutes les lampes connues (seules les allumées et joignables comptent).
    ///   - excluding: lampes à ignorer, par exemple la prise du chargeur de l'iPad.
    ///   - shortcutName: nom du raccourci iPhone (`ScreensSettings.allOffShortcutName`).
    static func forgottenLights(_ lights: [Light], excluding: Set<Light.ID> = [], shortcutName: String) -> PushMessage? {
        let forgotten = lights.filter { $0.isOn && $0.isReachable && !excluding.contains($0.id) }
        guard !forgotten.isEmpty else { return nil }
        var rooms: [String] = []
        var byRoom: [String: [String]] = [:]
        for light in forgotten {
            let room = light.roomName?.nonEmptyTrimmed ?? "Sans pièce"
            if byRoom[room] == nil { rooms.append(room) }
            byRoom[room, default: []].append(light.name)
        }
        let detail = rooms.map { "\($0) : \(byRoom[$0, default: []].joined(separator: ", "))" }.joined(separator: "\n")
        let count = forgotten.count
        let intro = count == 1 ? "1 lampe est restée allumée." : "\(count) lampes sont restées allumées."
        let shortcut = shortcutURL(named: shortcutName)
        return PushMessage(
            title: "Lampes oubliées",
            body: "\(intro)\n\(detail)",
            priority: .high,
            tags: ["bulb"],
            actions: shortcut.map { [PushAction(label: "Éteindre", url: $0, kind: .allOff)] } ?? [],
            tag: "lampes-oubliees"
        )
    }

    /// Trajet Waze : toucher la notification sur l'iPhone lance la navigation.
    static func waze(_ destination: WazeDestination) -> PushMessage {
        let url = WazeRules.navigationURL(destination.coordinates)
        return PushMessage(
            title: "Trajet vers \(destination.name)",
            body: "Touche pour lancer Waze.",
            priority: .high,
            tags: ["car"],
            click: url,
            actions: [PushAction(label: "Ouvrir Waze", url: url)]
        )
    }

    static func test(sentAt date: Date, format: FrenchFormat) -> PushMessage {
        PushMessage(
            title: "Test de Totem",
            body: "Notification d'essai envoyée à \(format.clock(date)). Si elle s'affiche, les notifications sont prêtes.",
            tags: ["white_check_mark"],
            tag: "test"
        )
    }
}

enum WazeRules {
    /// `https://waze.com/ul?ll=<lat>,<lon>&navigate=yes`, point décimal quelle que soit la langue.
    static func navigationURL(_ coordinates: Coordinates) -> URL {
        let ll = "\(decimal(coordinates.latitude)),\(decimal(coordinates.longitude))"
        return URL(string: "https://waze.com/ul?ll=\(ll)&navigate=yes")!
    }

    /// Six décimales (environ 10 cm), zéros de fin retirés.
    static func decimal(_ value: Double) -> String {
        var text = String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }

    /// Lit « 43,5975 » ou « 43.5975 ». Nil si illisible ou hors bornes.
    static func parseCoordinate(_ text: String, isLatitude: Bool) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite else { return nil }
        let limit = isLatitude ? 90.0 : 180.0
        return abs(value) <= limit ? value : nil
    }

    /// « 43.5975, 1.4122 » collé depuis Plans ou Google Maps.
    static func parsePair(_ text: String) -> Coordinates? {
        let parts = text.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " }).map(String.init)
        // Avec la virgule française, « 43,5975, 1,4122 » donne quatre morceaux.
        let candidates: [(String, String)]
        switch parts.count {
        case 2: candidates = [(parts[0], parts[1])]
        case 4: candidates = [("\(parts[0]).\(parts[1])", "\(parts[2]).\(parts[3])")]
        default: return nil
        }
        guard let (lat, lon) = candidates.first,
              let latitude = parseCoordinate(lat, isLatitude: true),
              let longitude = parseCoordinate(lon, isLatitude: false) else { return nil }
        return Coordinates(latitude: latitude, longitude: longitude)
    }
}
