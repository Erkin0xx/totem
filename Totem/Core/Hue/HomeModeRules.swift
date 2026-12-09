import Foundation

/// Mode de l'accueil lancé depuis Totem : la scène, sa pièce, et l'état de ses lampes une fois la scène posée.
/// Le pont ne dit pas quelle scène est active ; Totem retient celle qu'il a lancée et la marque tant que les
/// lampes de la pièce n'ont pas changé d'autre façon (toucher, curseur, app Hue, automatisation).
struct HomeModeMark: Hashable, Sendable {
    struct LampState: Hashable, Sendable {
        var isOn: Bool
        var brightness: Int
    }

    var sceneId: HueScene.ID
    var roomId: Room.ID?
    /// État relevé après le lancement ; nil tant que la scène s'installe.
    var states: [Light.ID: LampState]?
}

/// Modes de l'accueil (décision 029) : deux scènes favorites, « Chaleureux » et « Jour » par défaut, réglables
/// dans Réglages, Lumières, Modes de l'Accueil.
enum HomeModeRules {
    static let modeCount = 2
    /// Une fois la scène acceptée par le pont, le temps que ses lampes s'installent avant d'en relever l'état.
    static let settleDelay: Duration = .milliseconds(800)
    /// Écart de luminosité toléré : le pont arrondit les valeurs d'une scène.
    static let brightnessTolerance = 5

    /// Noms reconnus pour chaque mode, sans casse ni accents : le premier chaleureux, le second lumineux.
    static let defaultNames: [[String]] = [["chaleureux", "chaleureuse", "chaleur"], ["jour", "lumineux", "lumineuse"]]

    /// Les deux scènes des boutons. Pour chaque place : la scène choisie si elle existe encore, sinon une scène dont
    /// le nom ressemble au mode (dans l'ordre des pièces de l'accueil), sinon la première scène pas encore prise.
    /// Jamais deux fois la même scène.
    static func modes(scenes: [HueScene], chosen: [HueScene.ID?], homeRooms: [Room]) -> [HueScene] {
        let roomOrder = Dictionary(homeRooms.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = scenes.enumerated().sorted { a, b in
            let ra = a.element.roomId.flatMap { roomOrder[$0] } ?? Int.max
            let rb = b.element.roomId.flatMap { roomOrder[$0] } ?? Int.max
            return (ra, a.offset) < (rb, b.offset)
        }.map(\.element)
        var result: [HueScene] = []
        var taken = Set<HueScene.ID>()
        for place in 0..<modeCount {
            let id = chosen.indices.contains(place) ? chosen[place] : nil
            // Libre : ni déjà prise, ni choisie explicitement pour l'autre place.
            func isFree(_ scene: HueScene) -> Bool {
                !taken.contains(scene.id)
                    && !chosen.indices.contains { $0 != place && chosen[$0] == scene.id }
            }
            let otherNames = { (scene: HueScene) in
                (0..<modeCount).contains { $0 != place && matches(scene.name, place: $0) }
            }
            let pick = id.flatMap { id in scenes.first { $0.id == id && !taken.contains($0.id) } }
                ?? ordered.first { isFree($0) && matches($0.name, place: place) }
                ?? ordered.first { isFree($0) && !otherNames($0) }
                ?? ordered.first(where: isFree)
            guard let pick else { break }
            result.append(pick)
            taken.insert(pick.id)
        }
        return result
    }

    /// Scène que proposerait « Automatique » pour `place` : le choix de cette place retiré, celui de l'autre gardé.
    static func automatic(place: Int, scenes: [HueScene], chosen: [HueScene.ID?], homeRooms: [Room]) -> HueScene? {
        var withoutPlace = chosen
        if withoutPlace.indices.contains(place) { withoutPlace[place] = nil }
        let picks = modes(scenes: scenes, chosen: withoutPlace, homeRooms: homeRooms)
        return picks.indices.contains(place) ? picks[place] : nil
    }

    /// Choix enregistré pour `place`, s'il désigne encore une scène du pont ; sinon nil (automatique), pour que le
    /// sélecteur des Réglages ne reste jamais vide après la suppression d'une scène.
    static func choice(place: Int, chosen: [HueScene.ID?], scenes: [HueScene]) -> HueScene.ID? {
        guard chosen.indices.contains(place), let id = chosen[place] else { return nil }
        return scenes.contains { $0.id == id } ? id : nil
    }

    static func matches(_ name: String, place: Int) -> Bool {
        guard defaultNames.indices.contains(place) else { return false }
        let key = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
            .trimmingCharacters(in: .whitespaces)
        return defaultNames[place].contains { key == $0 || key.hasPrefix($0 + " ") }
    }

    /// Lampes que la scène touche : celles de sa pièce, sans la prise du chargeur ; toutes si elle n'a pas de pièce.
    static func lamps(of mark: HomeModeMark, lights: [Light], chargerId: Light.ID?) -> [Light] {
        HueHomeRules.shownLights(mark.roomId.map { room in lights.filter { $0.roomId == room } } ?? lights,
                                 chargerId: chargerId)
    }

    /// État à retenir une fois la scène installée.
    static func settled(_ mark: HomeModeMark, lights: [Light], chargerId: Light.ID?) -> HomeModeMark {
        var result = mark
        result.states = Dictionary(uniqueKeysWithValues: lamps(of: mark, lights: lights, chargerId: chargerId).map {
            ($0.id, HomeModeMark.LampState(isOn: $0.isOn, brightness: $0.brightness))
        })
        return result
    }

    /// Le mode reste marqué tant que la pièce est allumée et que ses lampes gardent l'état relevé.
    static func isActive(_ mark: HomeModeMark?, sceneId: HueScene.ID, lights: [Light], chargerId: Light.ID?) -> Bool {
        guard let mark, mark.sceneId == sceneId else { return false }
        let lamps = lamps(of: mark, lights: lights, chargerId: chargerId)
        guard let states = mark.states else { return true }
        guard lamps.contains(where: \.isOn) else { return false }
        return lamps.allSatisfy { lamp in
            guard let state = states[lamp.id] else { return false }
            guard lamp.isOn == state.isOn else { return false }
            return !lamp.isOn || abs(lamp.brightness - state.brightness) <= brightnessTolerance
        }
    }
}
