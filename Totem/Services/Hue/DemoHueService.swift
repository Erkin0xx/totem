import Foundation

/// Foyer de démonstration.
enum DemoHousehold: String, Sendable {
    /// Celui d'Erki : salon et chambre, scènes « Chaleureux » et « Jour », prise du chargeur au salon. C'est la démo
    /// de l'app (décision 029).
    case erki
    /// Cinq pièces (salon, chambre, cuisine, entrée, bureau) : gardé pour les tests et pour éprouver la mise en page
    /// (`-TotemDemoRooms 5`).
    case large
}

/// Appartement factice, selon `DemoHousehold`. Les commandes passent par les mêmes règles que le pont réel
/// (`HueMapping`), conversion de couleur comprise.
@MainActor
@Observable
final class DemoHueService: HueService {
    let mode = ServiceMode.demo
    private(set) var health = ServiceHealth.ok
    private(set) var connection = HueConnection.connected
    private(set) var lights: [Light]
    private(set) var rooms: [Room]
    private(set) var zones: [Zone] = [
        Zone(id: "demo-zone-jour", name: "Pièces de jour", groupedLightId: "demo-zone-jour-groupe",
             lightIds: ["demo-lampadaire", "demo-buffet", "demo-table", "demo-suspension"]),
    ]
    private(set) var scenes: [HueScene]
    private(set) var lastError: String?

    private let scenePresets: [HueScene.ID: [Light.ID: LightPatch]]
    @ObservationIgnored private let settings: SettingsStore?

    static let defaultChargerPlugId: Light.ID = "demo-prise-chargeur"

    var chargerPlugId: Light.ID? {
        settings?.value.hue.chargerPlugId ?? Self.defaultChargerPlugId
    }

    init(settings: SettingsStore? = nil, household: DemoHousehold = .large) {
        self.settings = settings
        if household == .erki {
            let erki = Self.erkiHome()
            let adjusted = Self.debugAdjusted(rooms: erki.rooms, lights: erki.lights)
            rooms = adjusted.rooms
            lights = adjusted.lights
            scenes = erki.scenes
            scenePresets = erki.presets
            zones = []
            return
        }
        let rooms = [
            Room(id: "demo-salon", name: "Salon", groupedLightId: "demo-salon-groupe"),
            Room(id: "demo-chambre", name: "Chambre", groupedLightId: "demo-chambre-groupe"),
            Room(id: "demo-cuisine", name: "Cuisine", groupedLightId: "demo-cuisine-groupe"),
            Room(id: "demo-entree", name: "Entrée", groupedLightId: "demo-entree-groupe"),
            Room(id: "demo-bureau-piece", name: "Bureau", groupedLightId: "demo-bureau-groupe"),
        ]
        func lamp(_ id: String, _ name: String, room: Room, on: Bool, _ brightness: Int, _ hex: String?, mirek: Int? = nil,
                  color: Bool = true, dimming: Bool = true, effects: [LightEffect] = []) -> Light {
            Light(id: id, name: name, roomId: room.id, roomName: room.name, isOn: on, brightness: brightness,
                  colorHex: hex, mirek: mirek, supportsColor: color, supportsTemperature: color,
                  supportsDimming: dimming, isReachable: true, effects: effects)
        }
        let salon = rooms[0], chambre = rooms[1], cuisine = rooms[2], entree = rooms[3], bureau = rooms[4]
        let lights = [
            lamp("demo-lampadaire", "Lampadaire", room: salon, on: true, 70, "#FFC46B", effects: [.candle, .fire, .sparkle]),
            lamp("demo-buffet", "Buffet", room: salon, on: true, 55, "#FF5C93"),
            lamp("demo-table", "Table", room: salon, on: true, 40, "#F6CE7E", mirek: 370),
            lamp("demo-bureau", "Bureau", room: salon, on: false, 60, "#FFE3BF", mirek: 300),
            lamp("demo-chevet", "Chevet", room: chambre, on: false, 35, "#FFB45C", effects: [.sunrise, .sunset]),
            lamp("demo-plafonnier", "Plafonnier", room: chambre, on: false, 80, "#FFF1DE", mirek: 250),
            lamp("demo-suspension", "Suspension", room: cuisine, on: false, 90, "#FFF1DE", mirek: 250),
            lamp("demo-applique", "Applique", room: entree, on: false, 50, "#FFE9C4"),
            lamp("demo-lampe-bureau", "Lampe de bureau", room: bureau, on: false, 100, "#FFF1DE", mirek: 233),
            lamp("demo-prise-chargeur", "Prise chargeur", room: bureau, on: true, 100, nil, color: false, dimming: false),
        ]
        let scenes = [
            HueScene(id: "demo-soiree", name: "Soirée", roomId: salon.id, roomName: salon.name),
            HueScene(id: "demo-cinema", name: "Cinéma", roomId: salon.id, roomName: salon.name),
            HueScene(id: "demo-lecture", name: "Lecture", roomId: salon.id, roomName: salon.name),
            HueScene(id: "demo-detente", name: "Détente", roomId: salon.id, roomName: salon.name),
            HueScene(id: "demo-nuit", name: "Nuit", roomId: chambre.id, roomName: chambre.name),
        ]
        let initial = lights
        func state(_ id: String) -> LightPatch {
            let light = initial.first { $0.id == id }!
            return LightPatch(on: light.isOn, brightness: light.brightness, colorHex: light.colorHex, mirek: light.mirek)
        }
        scenePresets = [
            "demo-soiree": Dictionary(uniqueKeysWithValues: ["demo-lampadaire", "demo-buffet", "demo-table", "demo-bureau"].map { ($0, state($0)) }),
            "demo-cinema": [
                "demo-lampadaire": LightPatch(on: true, brightness: 15, colorHex: "#FF8A3D"),
                "demo-buffet": LightPatch(on: true, brightness: 10, colorHex: "#7A5CFF"),
                "demo-table": LightPatch(on: false, brightness: 40, colorHex: "#F6CE7E", mirek: 370),
                "demo-bureau": LightPatch(on: false, brightness: 60, colorHex: "#FFE3BF", mirek: 300),
            ],
            "demo-lecture": [
                "demo-lampadaire": LightPatch(on: true, brightness: 90, colorHex: "#FFF1DE", mirek: 250),
                "demo-buffet": LightPatch(on: true, brightness: 40, colorHex: "#FFE3BF", mirek: 300),
                "demo-table": LightPatch(on: true, brightness: 80, colorHex: "#FFF1DE", mirek: 250),
                "demo-bureau": LightPatch(on: true, brightness: 100, colorHex: "#FFF1DE", mirek: 250),
            ],
            "demo-detente": [
                "demo-lampadaire": LightPatch(on: true, brightness: 45, colorHex: "#FFB45C"),
                "demo-buffet": LightPatch(on: true, brightness: 30, colorHex: "#FF9A76"),
                "demo-table": LightPatch(on: true, brightness: 25, colorHex: "#F6CE7E", mirek: 370),
                "demo-bureau": LightPatch(on: false, brightness: 60, colorHex: "#FFE3BF", mirek: 300),
            ],
            "demo-nuit": [
                "demo-chevet": LightPatch(on: true, brightness: 10, colorHex: "#FF8A3D"),
                "demo-plafonnier": LightPatch(on: false),
            ],
        ]
        let adjusted = Self.debugAdjusted(rooms: rooms, lights: lights)
        self.rooms = adjusted.rooms
        self.lights = adjusted.lights
        self.scenes = scenes
    }

    /// En Debug, pour les captures : `-TotemDemoUnreachable demo-plafonnier` rend cette lampe injoignable,
    /// `-TotemDemoOnlyRoom demo-salon` ne garde que cette pièce et ses lampes, `-TotemDemoLooseLamp YES` ajoute une
    /// lampe rangée dans aucune pièce.
    private static func debugAdjusted(rooms: [Room], lights: [Light]) -> (rooms: [Room], lights: [Light]) {
        #if DEBUG
        let defaults = UserDefaults.standard
        var rooms = rooms
        var lights = lights
        if let id = defaults.string(forKey: "TotemDemoUnreachable"), let index = lights.firstIndex(where: { $0.id == id }) {
            lights[index].isReachable = false
        }
        if let id = defaults.string(forKey: "TotemDemoOnlyRoom") {
            rooms = rooms.filter { $0.id == id }
            lights = lights.filter { $0.roomId == id }
        }
        if defaults.bool(forKey: "TotemDemoLooseLamp") {
            lights.append(Light(id: "demo-guirlande", name: "Guirlande", roomId: nil, roomName: nil, isOn: true,
                                brightness: 70, colorHex: "#FFD27A", mirek: nil, supportsColor: false,
                                supportsTemperature: false, supportsDimming: true, isReachable: true))
        }
        return (rooms, lights)
        #else
        (rooms, lights)
        #endif
    }

    func start() async {}
    func stop() {}

    func setLight(_ id: Light.ID, _ patch: LightPatch) async throws {
        guard !patch.isEmpty else { throw HueError.nothingToChange }
        guard let index = lights.firstIndex(where: { $0.id == id }) else { throw HueError.lightNotFound }
        try HueMapping.validate(patch, for: lights[index])
        lights[index] = HueMapping.applyLightPatch(patch, to: lights[index])
    }

    func setRoom(_ id: Room.ID, _ patch: LightPatch) async throws {
        guard !patch.isEmpty else { throw HueError.nothingToChange }
        guard rooms.contains(where: { $0.id == id }) else { throw HueError.roomNotFound }
        for index in lights.indices where lights[index].roomId == id {
            if patch.on != nil, lights[index].id == chargerPlugId { continue }
            lights[index] = HueMapping.applyLightPatch(HueMapping.restricted(patch, to: lights[index]), to: lights[index])
        }
    }

    func allOff() async throws {
        for index in lights.indices where lights[index].id != chargerPlugId {
            lights[index].isOn = false
        }
    }

    @discardableResult
    func activateScene(_ id: HueScene.ID) async throws -> Bool {
        guard let preset = scenePresets[id] else { throw HueError.sceneNotFound }
        for (lightId, patch) in preset {
            if let index = lights.firstIndex(where: { $0.id == lightId }) {
                lights[index] = Self.apply(patch, to: lights[index])
            }
        }
        return true
    }

    func playEffect(_ effect: LightEffect, on lightId: Light.ID) async throws {
        guard let index = lights.firstIndex(where: { $0.id == lightId }) else { throw HueError.lightNotFound }
        guard lights[index].effects.contains(effect) else { throw HueError.effectUnsupported }
        lights[index].activeEffect = effect
        lights[index].isOn = true
    }

    func stopEffect(on lightId: Light.ID) async throws {
        guard let index = lights.firstIndex(where: { $0.id == lightId }) else { throw HueError.lightNotFound }
        lights[index].activeEffect = nil
    }

    func blink(_ lightId: Light.ID) async throws {
        guard light(lightId) != nil else { throw HueError.lightNotFound }
    }

    func snapshot(_ lightIds: [Light.ID]) -> LightSnapshot {
        let states = lights.filter { lightIds.contains($0.id) }.map {
            LightState(lightId: $0.id, isOn: $0.isOn, brightness: $0.brightness, colorHex: $0.colorHex, mirek: $0.mirek,
                       activeEffect: $0.activeEffect)
        }
        return LightSnapshot(takenAt: Date(), states: states)
    }

    func restore(_ snapshot: LightSnapshot) async throws {
        for state in snapshot.states {
            if let index = lights.firstIndex(where: { $0.id == state.lightId }) {
                lights[index].isOn = state.isOn
                lights[index].brightness = state.brightness
                lights[index].colorHex = state.colorHex
                lights[index].mirek = state.mirek
                if !state.isOn {
                    lights[index].activeEffect = nil
                } else if lights[index].activeEffect != state.activeEffect {
                    lights[index].activeEffect = HueMapping.restorableEffect(state.activeEffect)
                }
            }
        }
    }

    @ObservationIgnored private var errorTask: Task<Void, Never>?

    func reportFailure(_ error: any Error) {
        guard let message = HueFailure.message(for: error), lastError != message else { return }
        lastError = message
        errorTask?.cancel()
        errorTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.lastError = nil
        }
    }

    func discoverBridges() async -> [BridgeCandidate] {
        [BridgeCandidate(id: "demo-pont", host: "192.168.1.20", name: "Pont Hue (démo)")]
    }

    func pair(host: String) async throws {}
    func unpair() {}

    /// Le foyer d'Erki : deux pièces, deux modes. Le salon est allumé dans sa scène « Chaleureux ».
    private static func erkiHome() -> (rooms: [Room], lights: [Light], scenes: [HueScene],
                                       presets: [HueScene.ID: [Light.ID: LightPatch]]) {
        let salon = Room(id: "demo-salon", name: "Salon", groupedLightId: "demo-salon-groupe")
        let chambre = Room(id: "demo-chambre", name: "Chambre", groupedLightId: "demo-chambre-groupe")
        func lamp(_ id: String, _ name: String, room: Room, on: Bool, _ brightness: Int, _ hex: String?,
                  mirek: Int? = nil, color: Bool = true, dimming: Bool = true, effects: [LightEffect] = []) -> Light {
            Light(id: id, name: name, roomId: room.id, roomName: room.name, isOn: on, brightness: brightness,
                  colorHex: hex, mirek: mirek, supportsColor: color, supportsTemperature: color,
                  supportsDimming: dimming, isReachable: true, effects: effects)
        }
        let lights = [
            lamp("demo-lampadaire", "Lampadaire", room: salon, on: true, 60, "#FFB45C", effects: [.candle, .fire, .sparkle]),
            lamp("demo-buffet", "Buffet", room: salon, on: true, 45, "#FF9A5C"),
            lamp("demo-table", "Table", room: salon, on: true, 50, "#F6CE7E", mirek: 370),
            lamp("demo-prise-chargeur", "Prise chargeur", room: salon, on: true, 100, nil, color: false, dimming: false),
            lamp("demo-chevet", "Chevet", room: chambre, on: false, 35, "#FFB45C", effects: [.sunrise, .sunset]),
            lamp("demo-plafonnier", "Plafonnier", room: chambre, on: false, 80, "#FFF1DE", mirek: 250),
        ]
        let scenes = [
            HueScene(id: "demo-chaleureux", name: "Chaleureux", roomId: salon.id, roomName: salon.name),
            HueScene(id: "demo-jour", name: "Jour", roomId: salon.id, roomName: salon.name),
            HueScene(id: "demo-cinema", name: "Cinéma", roomId: salon.id, roomName: salon.name),
            HueScene(id: "demo-chambre-chaleureux", name: "Chaleureux", roomId: chambre.id, roomName: chambre.name),
            HueScene(id: "demo-nuit", name: "Nuit", roomId: chambre.id, roomName: chambre.name),
        ]
        let presets: [HueScene.ID: [Light.ID: LightPatch]] = [
            "demo-chaleureux": [
                "demo-lampadaire": LightPatch(on: true, brightness: 60, colorHex: "#FFB45C"),
                "demo-buffet": LightPatch(on: true, brightness: 45, colorHex: "#FF9A5C"),
                "demo-table": LightPatch(on: true, brightness: 50, colorHex: "#F6CE7E", mirek: 370),
            ],
            "demo-jour": [
                "demo-lampadaire": LightPatch(on: true, brightness: 100, colorHex: "#FFF1DE", mirek: 250),
                "demo-buffet": LightPatch(on: true, brightness: 90, colorHex: "#FFF1DE", mirek: 250),
                "demo-table": LightPatch(on: true, brightness: 100, colorHex: "#FFF6EC", mirek: 220),
            ],
            "demo-cinema": [
                "demo-lampadaire": LightPatch(on: true, brightness: 15, colorHex: "#FF8A3D"),
                "demo-buffet": LightPatch(on: true, brightness: 10, colorHex: "#7A5CFF"),
                "demo-table": LightPatch(on: false, brightness: 50, colorHex: "#F6CE7E", mirek: 370),
            ],
            "demo-chambre-chaleureux": [
                "demo-chevet": LightPatch(on: true, brightness: 45, colorHex: "#FFB45C"),
                "demo-plafonnier": LightPatch(on: true, brightness: 40, colorHex: "#FFC98A"),
            ],
            "demo-nuit": [
                "demo-chevet": LightPatch(on: true, brightness: 10, colorHex: "#FF8A3D"),
                "demo-plafonnier": LightPatch(on: false),
            ],
        ]
        return ([salon, chambre], lights, scenes, presets)
    }

    /// Positions des lampes factices sur le plan par défaut (12 x 8 m), pour que la page Plan soit parlante en démo.
    static let planPositions: [LampPosition] = [
        LampPosition(hueId: "demo-applique", name: "Applique", room: "Entrée", x: 1.2, y: 1.2),
        LampPosition(hueId: "demo-suspension", name: "Suspension", room: "Cuisine", x: 4.2, y: 1.8),
        LampPosition(hueId: "demo-lampadaire", name: "Lampadaire", room: "Salon", x: 1.6, y: 5.2),
        LampPosition(hueId: "demo-table", name: "Table", room: "Salon", x: 4.6, y: 4.6),
        LampPosition(hueId: "demo-buffet", name: "Buffet", room: "Salon", x: 4.4, y: 7.0),
        LampPosition(hueId: "demo-bureau", name: "Bureau", room: "Salon", x: 1.6, y: 7.0),
        LampPosition(hueId: "demo-plafonnier", name: "Plafonnier", room: "Chambre", x: 9.0, y: 5.4),
        LampPosition(hueId: "demo-chevet", name: "Chevet", room: "Chambre", x: 10.8, y: 6.9),
        LampPosition(hueId: "demo-lampe-bureau", name: "Lampe de bureau", room: "Bureau", x: 9.4, y: 1.6),
        LampPosition(hueId: "demo-prise-chargeur", name: "Prise chargeur", room: "Bureau", x: 11.0, y: 2.8),
    ]

    /// État d'un préréglage de scène : couleur et température sont recopiées telles quelles.
    static func apply(_ patch: LightPatch, to light: Light) -> Light {
        var result = light
        if let on = patch.on { result.isOn = on }
        if let brightness = patch.brightness, light.supportsDimming { result.brightness = min(100, max(1, brightness)) }
        if let hex = patch.colorHex {
            result.colorHex = hex.uppercased()
            result.mirek = patch.mirek
        } else if let mirek = patch.mirek {
            let clamped = HueColor.clampMirek(mirek)
            result.mirek = clamped
            result.colorHex = HueColor.mirekToHex(clamped)
        }
        result.activeEffect = nil
        return result
    }
}
