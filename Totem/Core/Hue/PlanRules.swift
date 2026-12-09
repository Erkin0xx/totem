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
    /// exclue) : aucune lampe n'est perdue. Une pièce qui ne contient que la prise du chargeur n'a rien à montrer ni
    /// à commander : elle est écartée.
    static func entries(rooms: [Room], lights: [Light], chargerId: Light.ID?) -> [PlanRoomEntry] {
        let entries = rooms.filter { room in
            let members = lights.filter { $0.roomId == room.id }
            return members.isEmpty || members.contains { $0.id != chargerId }
        }
        .map(PlanRoomEntry.room)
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

    /// Lignes de tuiles pour `count` lampes à `columns` par ligne.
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

    /// Toucher sur une lampe, tuile ou plan dessiné : l'allumer ou l'éteindre. Son réglage s'ouvre à la place si
    /// elle ne répond pas, ou si c'est la prise du chargeur : seule la règle de charge la commande (décision 004),
    /// un toucher couperait l'alimentation de l'iPad.
    static func tap(_ light: Light, chargerId: Light.ID?) -> PlanLampTap {
        guard light.isReachable, light.id != chargerId else { return .openPanel }
        return .send(LightPatch(on: !light.isOn))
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

    /// Niveau (0 à 100) d'une position du curseur vertical, de 0 en bas à 1 en haut.
    static func level(_ fraction: Double) -> Int {
        Int((SliderTracking.clamped(fraction) * 100).rounded())
    }

    /// Commande de pièce pour un niveau de curseur (accueil, Plan, VoiceOver). En bas, la pièce s'éteint, comme au
    /// centre de contrôle. Au-dessus, une pièce éteinte s'allume à ce niveau ; une pièce allumée, même en partie, ne
    /// reçoit que la luminosité : monter ou baisser le curseur ne rallume jamais une lampe éteinte, comme le curseur
    /// d'une pièce dans l'app Hue. Pour la rallumer : sa tuile, ou l'interrupteur de la pièce (éteindre, puis
    /// rallumer). `isLit` : une lampe graduable de la pièce est allumée.
    static func roomPatch(level: Int, isLit: Bool) -> LightPatch {
        guard level > 0 else { return LightPatch(on: false) }
        let brightness = min(100, level)
        return isLit ? LightPatch(brightness: brightness) : LightPatch(on: true, brightness: brightness)
    }
}
