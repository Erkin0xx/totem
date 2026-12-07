import Foundation

/// Référence CLIP v2 vers une autre ressource.
struct ClipRef: Hashable, Sendable {
    var rid: String
    var rtype: String

    init(rid: String, rtype: String) {
        self.rid = rid
        self.rtype = rtype
    }

    init?(_ json: HueJSON?) {
        guard let rid = json?["rid"]?.string, let rtype = json?["rtype"]?.string else { return nil }
        self.init(rid: rid, rtype: rtype)
    }

    static func list(_ json: HueJSON?) -> [ClipRef] {
        (json?.array ?? []).compactMap(ClipRef.init)
    }
}

/// Lecture tolérante d'une ressource `light` : seuls `id` est obligatoire.
struct ClipLight: Sendable {
    var id: String
    var owner: ClipRef?
    var name: String?
    var isOn: Bool
    var brightness: Double?
    var hasColorTemperature: Bool
    var mirek: Double?
    var xy: HueXY?
    var effectValues: [String]
    var effectStatus: String?
    var timedEffectValues: [String]
    var timedEffectStatus: String?

    init?(_ json: HueJSON) {
        guard let id = json["id"]?.string else { return nil }
        self.id = id
        owner = ClipRef(json["owner"])
        name = json["metadata"]?["name"]?.string
        isOn = json["on"]?["on"]?.bool ?? false
        brightness = json["dimming"]?["brightness"]?.double
        let temperature = json["color_temperature"]
        hasColorTemperature = temperature?.object != nil
        if let temperature, temperature["mirek_valid"]?.bool != false, let value = temperature["mirek"]?.double {
            mirek = value
        } else {
            mirek = nil
        }
        if let x = json["color"]?["xy"]?["x"]?.double, let y = json["color"]?["xy"]?["y"]?.double {
            xy = HueXY(x: x, y: y)
        } else if json["color"]?.object != nil {
            xy = .d65
        } else {
            xy = nil
        }
        effectValues = (json["effects"]?["effect_values"]?.array ?? []).compactMap(\.string)
        effectStatus = json["effects"]?["status"]?.string
        timedEffectValues = (json["timed_effects"]?["effect_values"]?.array ?? []).compactMap(\.string)
        timedEffectStatus = json["timed_effects"]?["status"]?.string
    }
}

/// Pièce ou zone.
struct ClipGroup: Sendable {
    var id: String
    var name: String?
    var children: [ClipRef]
    var services: [ClipRef]

    init?(_ json: HueJSON) {
        guard let id = json["id"]?.string else { return nil }
        self.id = id
        name = json["metadata"]?["name"]?.string
        children = ClipRef.list(json["children"])
        services = ClipRef.list(json["services"])
    }

    var groupedLightId: String? {
        services.first { $0.rtype == "grouped_light" }?.rid
    }
}

struct ClipDevice: Sendable {
    var id: String
    var name: String?
    var services: [ClipRef]

    init?(_ json: HueJSON) {
        guard let id = json["id"]?.string else { return nil }
        self.id = id
        name = json["metadata"]?["name"]?.string
        services = ClipRef.list(json["services"])
    }
}

struct ClipConnectivity: Sendable {
    var id: String
    var owner: ClipRef?
    var status: String?

    init?(_ json: HueJSON) {
        guard let id = json["id"]?.string else { return nil }
        self.id = id
        owner = ClipRef(json["owner"])
        status = json["status"]?.string
    }
}

struct ClipScene: Sendable {
    var id: String
    var name: String?
    var group: ClipRef?
    /// Action de chaque lampe : même forme qu'un corps de PUT sur `light`.
    var actions: [(target: ClipRef, action: HueJSON)]

    init?(_ json: HueJSON) {
        guard let id = json["id"]?.string else { return nil }
        self.id = id
        name = json["metadata"]?["name"]?.string
        group = ClipRef(json["group"])
        actions = (json["actions"]?.array ?? []).compactMap { item in
            guard let target = ClipRef(item["target"]), let action = item["action"] else { return nil }
            return (target, action)
        }
    }
}

/// Ressources CLIP v2 connues, par type, dans l'ordre de lecture du pont.
struct HueResources: Equatable, Sendable {
    static let trackedTypes = ["light", "room", "zone", "device", "zigbee_connectivity", "scene", "grouped_light", "bridge_home"]

    private var items: [String: [String: HueJSON]] = [:]
    private var order: [String: [String]] = [:]

    init() {}

    func list(_ type: String) -> [HueJSON] {
        guard let ids = order[type], let byId = items[type] else { return [] }
        return ids.compactMap { byId[$0] }
    }

    func resource(_ type: String, id: String) -> HueJSON? {
        items[type]?[id]
    }

    /// Remplace tout un type ; renvoie le nombre d'éléments ignorés faute d'identifiant.
    @discardableResult
    mutating func replace(_ type: String, with resources: [HueJSON]) -> Int {
        var byId: [String: HueJSON] = [:]
        var ids: [String] = []
        var ignored = 0
        for resource in resources {
            guard let id = resource["id"]?.string else {
                ignored += 1
                continue
            }
            if byId[id] == nil { ids.append(id) }
            byId[id] = resource
        }
        items[type] = byId
        order[type] = ids
        return ignored
    }

    /// Ajoute ou remplace une ressource complète.
    mutating func insert(_ resource: HueJSON) {
        guard let type = resource["type"]?.string, let id = resource["id"]?.string else { return }
        if items[type]?[id] == nil { order[type, default: []].append(id) }
        items[type, default: [:]][id] = resource
    }

    /// Fusionne une mise à jour partielle. Une ressource inconnue est ignorée : sa forme complète arrivera par `add` ou à la relecture.
    @discardableResult
    mutating func merge(_ update: HueJSON) -> Bool {
        guard let type = update["type"]?.string, let id = update["id"]?.string,
              let current = items[type]?[id] else { return false }
        let merged = current.merging(update)
        guard merged != current else { return false }
        items[type]?[id] = merged
        return true
    }

    /// Fusionne un état attendu (corps de PUT ou action de scène) dans une ressource connue.
    @discardableResult
    mutating func merge(_ body: HueJSON, into type: String, id: String) -> Bool {
        guard let current = items[type]?[id] else { return false }
        let merged = current.merging(body)
        guard merged != current else { return false }
        items[type]?[id] = merged
        return true
    }

    @discardableResult
    mutating func remove(_ type: String, id: String) -> Bool {
        guard items[type]?.removeValue(forKey: id) != nil else { return false }
        order[type]?.removeAll { $0 == id }
        return true
    }

    /// Applique un événement du flux ; vrai si l'état a changé.
    @discardableResult
    mutating func apply(_ event: HueEvent) -> Bool {
        var changed = false
        for resource in event.resources {
            guard let type = resource["type"]?.string, Self.trackedTypes.contains(type) else { continue }
            switch event.kind {
            case .update:
                if merge(resource) { changed = true }
            case .add:
                insert(resource)
                changed = true
            case .delete:
                if let id = resource["id"]?.string, remove(type, id: id) { changed = true }
            case .error:
                break
            }
        }
        return changed
    }
}
