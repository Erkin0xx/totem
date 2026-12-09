import CoreGraphics
import Foundation

/// Forme de la vue Pièces de la page Plan (décision 031).
enum PlanRoomsLayout: Equatable, Sendable {
    /// Une grande carte par pièce, côte à côte, sur toute la hauteur : rien ne défile.
    case columns(Int)
    /// Liste des pièces à gauche, grande carte de la pièce choisie à droite.
    case list
}

/// Un groupe de lampes de la vue Pièces : une pièce du pont, ou les lampes que le pont ne range dans aucune pièce.
enum PlanRoomEntry: Identifiable, Hashable, Sendable {
    case room(Room)
    case unassigned

    var id: String {
        switch self {
        case .room(let room): "room-" + room.id
        case .unassigned: "unassigned"
        }
    }

    var name: String {
        switch self {
        case .room(let room): room.name
        case .unassigned: "Autres lampes"
        }
    }

    var room: Room? {
        if case .room(let room) = self { return room }
        return nil
    }
}

/// Scènes d'une pièce : les deux mises en avant (grands boutons), puis les autres (feuille de choix).
struct PlanRoomScenes: Equatable, Sendable {
    var featured: [HueScene] = []
    var others: [HueScene] = []
}

/// Ce que fait un toucher sur la tuile d'une lampe.
enum PlanLampTap: Equatable, Sendable {
    case send(LightPatch)
    /// Lampe injoignable : rien à envoyer, son réglage explique pourquoi.
    case openPanel
}

/// Règles de la vue Pièces de la page Plan (décision 031), sans réseau ni horloge.
enum PlanRules {
    /// Jusqu'à trois pièces, une carte chacune sur toute la hauteur ; au-delà, liste et détail.
    static let maxColumns = 3
    static let featuredSceneCount = 2
    /// Largeur minimale d'une tuile de lampe : nom sur une ligne, picto et état lisibles.
    static let minLampTileWidth: CGFloat = 116

    static func layout(entryCount: Int) -> PlanRoomsLayout {
        entryCount > maxColumns ? .list : .columns(max(1, entryCount))
    }

    /// Pièces du pont dans leur ordre, puis « Autres lampes » s'il reste des lampes sans pièce (prise du chargeur
    /// exclue) : aucune lampe n'est perdue.
    static func entries(rooms: [Room], lights: [Light], chargerId: Light.ID?) -> [PlanRoomEntry] {
        let entries = rooms.map(PlanRoomEntry.room)
        return unassignedLamps(lights: lights, rooms: rooms, chargerId: chargerId).isEmpty
            ? entries : entries + [.unassigned]
    }

    /// Lampes d'une pièce telles que les tuiles les montrent : sans la prise du chargeur, que seule la règle de
    /// charge pilote (décision 004).
    static func lamps(of entry: PlanRoomEntry, lights: [Light], rooms: [Room], chargerId: Light.ID?) -> [Light] {
        switch entry {
        case .room(let room):
            HueHomeRules.shownLights(lights.filter { $0.roomId == room.id }, chargerId: chargerId)
        case .unassigned:
            unassignedLamps(lights: lights, rooms: rooms, chargerId: chargerId)
        }
    }

    /// Lampes hors de toute pièce connue, prise du chargeur exclue.
    static func unassignedLamps(lights: [Light], rooms: [Room], chargerId: Light.ID?) -> [Light] {
        let ids = Set(rooms.map(\.id))
        return HueHomeRules.shownLights(lights.filter { $0.roomId.map { !ids.contains($0) } ?? true },
                                        chargerId: chargerId)
    }

    /// Tuiles par ligne dans `width` : autant que la largeur minimale en laisse, au moins une.
    static func lampColumns(width: CGFloat, spacing: CGFloat, minTileWidth: CGFloat = minLampTileWidth) -> Int {
        guard width.isFinite, width > 0 else { return 1 }
        return max(1, Int((width + spacing) / (minTileWidth + spacing)))
    }

    static func lampRows(count: Int, columns: Int) -> Int {
        guard count > 0 else { return 0 }
        let perRow = max(1, columns)
        return (count + perRow - 1) / perRow
    }

    /// Lignes de tuiles montrées avant que la grille ne défile dans sa carte : le curseur et les scènes gardent
    /// toujours au moins la moitié de la hauteur.
    static func maxLampRows(_ layout: PlanRoomsLayout) -> Int {
        switch layout {
        case .columns: 2
        case .list: 3
        }
    }

    /// Hauteur d'une ligne de la liste des pièces : elles se partagent la hauteur de la liste, entre 72 et 112 pt.
    /// Au-delà, des lignes trop hautes ; en deçà, la liste défile.
    static func listRowHeight(available: CGFloat, count: Int, spacing: CGFloat) -> CGFloat {
        guard count > 0, available.isFinite, available > 0 else { return 72 }
        let share = (available - CGFloat(count - 1) * spacing) / CGFloat(count)
        return min(112, max(72, share.rounded(.down)))
    }

    /// Largeur du curseur vertical : large comme celui du centre de contrôle quand la carte le permet.
    static func sliderWidth(_ layout: PlanRoomsLayout) -> CGFloat {
        switch layout {
        case .columns(let count): count <= 1 ? 160 : (count == 2 ? 124 : 96)
        case .list: 136
        }
    }

    /// Scènes de la pièce. Pour chaque place : le mode de l'accueil s'il est dans cette pièce, sinon la première
    /// scène de la pièce dont le nom ressemble au mode (Chaleureux, Jour). Les places restées vides prennent les
    /// premières scènes restantes, pour que chaque pièce montre ses deux grands boutons dès qu'elle a deux scènes.
    /// Les autres, dans l'ordre du pont, restent à un toucher.
    static func scenes(roomId: Room.ID, scenes: [HueScene], modes: [HueScene]) -> PlanRoomScenes {
        let own = scenes.filter { $0.roomId == roomId }
        var featured: [HueScene] = []
        for place in 0..<featuredSceneCount {
            let mode = modes.indices.contains(place) ? modes[place] : nil
            let taken = Set(featured.map(\.id))
            let pick = mode.flatMap { mode in own.first { $0.id == mode.id && !taken.contains($0.id) } }
                ?? own.first { !taken.contains($0.id) && HomeModeRules.matches($0.name, place: place) }
            if let pick { featured.append(pick) }
        }
        for scene in own where featured.count < featuredSceneCount && !featured.contains(scene) {
            featured.append(scene)
        }
        // Ordre des places : le mode chaleureux avant le mode lumineux, comme sur l'accueil.
        featured = featured.enumerated()
            .sorted { (place(of: $0.element, modes: modes), $0.offset) < (place(of: $1.element, modes: modes), $1.offset) }
            .map(\.element)
        return PlanRoomScenes(featured: featured, others: own.filter { !featured.contains($0) })
    }

    private static func place(of scene: HueScene, modes: [HueScene]) -> Int {
        if let index = modes.firstIndex(where: { $0.id == scene.id }) { return index }
        if let index = (0..<featuredSceneCount).first(where: { HomeModeRules.matches(scene.name, place: $0) }) {
            return index
        }
        return featuredSceneCount
    }

    /// Picto d'une scène d'après son nom, sans casse ni accents ; une étincelle à défaut.
    static func sceneSymbol(_ name: String) -> String {
        let key = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
        let table: [(words: [String], symbol: String)] = [
            (["chaleur"], "flame"),
            (["jour", "lumineu", "energie", "concentr"], "sun.max"),
            (["nuit", "dodo", "sommeil"], "moon.stars"),
            (["cinema", "film", "tele"], "tv"),
            (["lecture", "lire"], "book"),
            (["soir", "detente", "relax", "calme"], "sofa"),
            (["reveil", "matin", "aube"], "sunrise"),
        ]
        return table.first { entry in entry.words.contains { key.contains($0) } }?.symbol ?? "sparkles"
    }

    /// Toucher sur une tuile : allumer ou éteindre la lampe, ou ouvrir son réglage si elle ne répond pas.
    static func tap(_ light: Light) -> PlanLampTap {
        light.isReachable ? .send(LightPatch(on: !light.isOn)) : .openPanel
    }

    /// État court d'une pièce, comme sur l'accueil : « 52 % », « 2 sur 3 », « Éteinte », « Injoignable ».
    static func roomStatus(_ state: LampTileState, brightness: Int?) -> String {
        switch state {
        case .on: brightness.map { "\($0)\u{202F}%" } ?? "Allumée"
        case .partial(let lit, let total): "\(lit) sur \(total)"
        case .off: "Éteinte"
        case .unreachable: "Injoignable"
        }
    }

    /// Position du curseur vertical (0 à 100) : la luminosité de la pièce allumée, le bas quand elle est éteinte.
    static func sliderLevel(isOn: Bool, brightness: Int?) -> Int {
        guard isOn else { return 0 }
        return min(100, max(1, brightness ?? 100))
    }

    /// Luminosité visée par un glissement relatif : la position au début du geste plus le déplacement, en
    /// fraction de la hauteur du curseur (vers le haut, plus clair). Jamais sous 1 % : on éteint à l'interrupteur.
    /// Valeur à envoyer pendant un glissement sur le curseur vertical ; nil : rien à envoyer. Tant que le geste
    /// n'a rien envoyé (`engaged` faux), il ne s'engage que s'il est surtout vertical, s'il change la valeur, et,
    /// pièce éteinte, seulement vers le haut : un balayage de page commencé sur le curseur n'allume pas la pièce
    /// à 1 % et ne recale pas une pièce à moitié allumée. Une fois engagé, il suit le doigt, retour au départ compris.
    static func draggedLevel(start: Int, translation: CGSize, height: CGFloat, engaged: Bool) -> Int? {
        let level = draggedLevel(start: start, translation: translation.height, height: height)
        if engaged { return level }
        guard abs(translation.height) > abs(translation.width) else { return nil }
        if start == 0 && translation.height >= 0 { return nil }
        return level == start ? nil : level
    }

    static func draggedLevel(start: Int, translation: CGFloat, height: CGFloat) -> Int {
        guard height > 0 else { return min(100, max(1, start)) }
        let level = Double(start) - Double(translation / height) * 100
        return min(100, max(1, Int(level.rounded())))
    }
}
