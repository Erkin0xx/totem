import Foundation

/// Passage des ressources CLIP v2 au modèle de Totem, et du modèle aux corps de PUT.
enum HueMapping {
    private static let french = Locale(identifier: "fr_FR")

    // MARK: Lecture

    static func lights(from resources: HueResources) -> [Light] {
        let devices = resources.list("device").compactMap(ClipDevice.init)
        let rooms = resources.list("room").compactMap(ClipGroup.init)
        var deviceOfLight: [String: String] = [:]
        var deviceNames: [String: String] = [:]
        for device in devices {
            deviceNames[device.id] = device.name
            for service in device.services where service.rtype == "light" {
                deviceOfLight[service.rid] = device.id
            }
        }
        var statusOfDevice: [String: String] = [:]
        for connectivity in resources.list("zigbee_connectivity").compactMap(ClipConnectivity.init) {
            if let owner = connectivity.owner, owner.rtype == "device", let status = connectivity.status {
                statusOfDevice[owner.rid] = status
            }
        }
        var roomOfChild: [String: ClipGroup] = [:]
        for room in rooms {
            for child in room.children where roomOfChild[child.rid] == nil {
                roomOfChild[child.rid] = room
            }
        }

        let lights = resources.list("light").compactMap(ClipLight.init).map { clip -> Light in
            let deviceId = deviceOfLight[clip.id] ?? (clip.owner?.rtype == "device" ? clip.owner?.rid : nil)
            let room = deviceId.flatMap { roomOfChild[$0] } ?? roomOfChild[clip.id]
            let mirek = clip.mirek.map { Int(jsRound($0)) }
            let colorHex = clip.xy.map(HueColor.xyToHex) ?? mirek.map(HueColor.mirekToHex)
            let status = deviceId.flatMap { statusOfDevice[$0] }
            let effects = (clip.effectValues + clip.timedEffectValues).compactMap(LightEffect.init(rawValue:))
            let active = [clip.effectStatus, clip.timedEffectStatus].compactMap { $0.flatMap(LightEffect.init(rawValue:)) }.first
            return Light(
                id: clip.id,
                name: clip.name ?? deviceId.flatMap { deviceNames[$0] } ?? "Lampe",
                roomId: room?.id,
                roomName: room.map { $0.name ?? "Pièce" },
                isOn: clip.isOn,
                brightness: clip.brightness.map { min(100, max(1, Int(jsRound($0)))) } ?? 100,
                colorHex: colorHex,
                mirek: mirek,
                supportsColor: clip.xy != nil,
                supportsTemperature: clip.hasColorTemperature,
                supportsDimming: clip.brightness != nil,
                isReachable: status == nil || status == "connected",
                effects: effects,
                activeEffect: active
            )
        }
        return lights.sorted { lhs, rhs in
            orderedByRoomThenName(lhs.roomName, lhs.name, rhs.roomName, rhs.name)
        }
    }

    static func rooms(from resources: HueResources) -> [Room] {
        resources.list("room").compactMap(ClipGroup.init)
            .map { Room(id: $0.id, name: $0.name ?? "Pièce", groupedLightId: $0.groupedLightId) }
            .sorted { compare($0.name, $1.name) == .orderedAscending }
    }

    static func zones(from resources: HueResources) -> [Zone] {
        var lightsOfDevice: [String: [String]] = [:]
        for device in resources.list("device").compactMap(ClipDevice.init) {
            lightsOfDevice[device.id] = device.services.filter { $0.rtype == "light" }.map(\.rid)
        }
        return resources.list("zone").compactMap(ClipGroup.init)
            .map { zone in
                let lightIds = zone.children.flatMap { child -> [String] in
                    switch child.rtype {
                    case "light": [child.rid]
                    case "device": lightsOfDevice[child.rid] ?? []
                    default: []
                    }
                }
                return Zone(id: zone.id, name: zone.name ?? "Zone", groupedLightId: zone.groupedLightId, lightIds: lightIds)
            }
            .sorted { compare($0.name, $1.name) == .orderedAscending }
    }

    static func scenes(from resources: HueResources) -> [HueScene] {
        var roomNames: [String: String] = [:]
        for room in resources.list("room").compactMap(ClipGroup.init) {
            roomNames[room.id] = room.name ?? "Pièce"
        }
        return resources.list("scene").compactMap(ClipScene.init)
            .map { scene in
                let roomId = scene.group.flatMap { group in
                    group.rtype == "room" && roomNames[group.rid] != nil ? group.rid : nil
                }
                return HueScene(id: scene.id, name: scene.name ?? "Scène", roomId: roomId, roomName: roomId.flatMap { roomNames[$0] })
            }
            .sorted { orderedByRoomThenName($0.roomName, $0.name, $1.roomName, $1.name) }
    }

    /// Groupe qui commande toute la maison.
    static func homeGroupId(from resources: HueResources) -> String? {
        for home in resources.list("bridge_home") {
            if let service = ClipRef.list(home["services"]).first(where: { $0.rtype == "grouped_light" }) {
                return service.rid
            }
        }
        return resources.list("grouped_light").first { ClipRef($0["owner"])?.rtype == "bridge_home" }?["id"]?.string
    }

    /// Actions d'une scène par lampe, pour afficher l'état attendu dès que le rappel est accepté.
    static func sceneActions(_ sceneId: String, in resources: HueResources) -> [(lightId: String, action: HueJSON)] {
        guard let json = resources.resource("scene", id: sceneId), let scene = ClipScene(json) else { return [] }
        return scene.actions.filter { $0.target.rtype == "light" }.map { ($0.target.rid, $0.action) }
    }

    // MARK: État attendu

    /// État d'une lampe après une commande réussie. Sert à la démo et à la réponse optimiste.
    static func applyLightPatch(_ patch: LightPatch, to light: Light) -> Light {
        var result = light
        if let on = patch.on { result.isOn = on }
        if let brightness = patch.brightness, light.supportsDimming {
            result.brightness = min(100, max(1, brightness))
        }
        if let hex = patch.colorHex {
            result.colorHex = hex.uppercased()
            result.mirek = nil
        } else if let mirek = patch.mirek {
            let clamped = HueColor.clampMirek(mirek)
            result.mirek = clamped
            result.colorHex = HueColor.mirekToHex(clamped)
        }
        return result
    }

    /// Refus avant envoi de ce que la lampe ne sait pas faire.
    static func validate(_ patch: LightPatch, for light: Light) throws {
        guard !patch.isEmpty else { throw HueError.nothingToChange }
        if patch.colorHex != nil {
            guard light.supportsColor else { throw HueError.colorUnsupported }
        } else if patch.mirek != nil, !light.supportsTemperature {
            throw HueError.temperatureUnsupported
        }
    }

    /// Patch réduit à ce que la lampe sait faire (commande de groupe vue depuis une lampe).
    static func restricted(_ patch: LightPatch, to light: Light) -> LightPatch {
        var result = patch
        if !light.supportsColor { result.colorHex = nil }
        if !light.supportsTemperature, result.colorHex == nil { result.mirek = nil }
        if !light.supportsDimming { result.brightness = nil }
        return result
    }

    // MARK: Corps des PUT

    /// Corps de `PUT /resource/light/<id>`. Couleur et température ensemble : seule la couleur part.
    static func patchToClip(_ patch: LightPatch, supportsColor: Bool, supportsTemperature: Bool) throws -> HueJSON {
        if patch.colorHex != nil, !supportsColor { throw HueError.colorUnsupported }
        if patch.colorHex == nil, patch.mirek != nil, !supportsTemperature { throw HueError.temperatureUnsupported }
        return groupBody(patch)
    }

    static func patchToClip(_ patch: LightPatch, for light: Light) throws -> HueJSON {
        try patchToClip(patch, supportsColor: light.supportsColor, supportsTemperature: light.supportsTemperature)
    }

    /// Corps de `PUT /resource/grouped_light/<id>` : pas de contrôle des capacités, le pont applique ce que chaque lampe sait faire.
    static func groupBody(_ patch: LightPatch) -> HueJSON {
        var body: [String: HueJSON] = [:]
        if let on = patch.on { body["on"] = ["on": .bool(on)] }
        if let brightness = patch.brightness {
            body["dimming"] = ["brightness": .number(Double(min(100, max(1, brightness))))]
        }
        if let hex = patch.colorHex, let xy = HueColor.hexToXy(hex) {
            body["color"] = ["xy": ["x": .number(xy.x), "y": .number(xy.y)]]
        } else if let mirek = patch.mirek {
            body["color_temperature"] = ["mirek": .number(Double(HueColor.clampMirek(mirek)))]
        }
        if let duration = patch.transitionMs {
            body["dynamics"] = ["duration": .number(Double(min(60_000, max(0, duration))))]
        }
        return .object(body)
    }

    static let sceneRecallBody: HueJSON = ["recall": ["action": "active"]]
    static let blinkBody: HueJSON = ["alert": ["action": "breathe"]]

    /// Durée des effets temporisés lancés depuis Totem.
    static let timedEffectDurationMs = 30 * 60 * 1000

    static func effectBody(_ effect: LightEffect) -> HueJSON {
        if effect.isTimed {
            return ["timed_effects": ["effect": .string(effect.rawValue), "duration": .number(Double(timedEffectDurationMs))]]
        }
        return ["effects": ["effect": .string(effect.rawValue)]]
    }

    /// Effet à rétablir après un mode. Un lever ou coucher de soleil n'est pas relancé : il repartirait
    /// de zéro pour trente minutes, ce qui n'est plus l'ambiance de l'instantané.
    static func restorableEffect(_ effect: LightEffect?) -> LightEffect? {
        guard let effect, !effect.isTimed else { return nil }
        return effect
    }

    static func stopEffectBody(timed: Bool) -> HueJSON {
        timed ? ["timed_effects": ["effect": "no_effect"]] : ["effects": ["effect": "no_effect"]]
    }

    /// Ce que le pont renverra après ce corps : la température devient valide ou non selon le mode.
    static func expectedState(after body: HueJSON) -> HueJSON {
        guard var object = body.object else { return body }
        object.removeValue(forKey: "dynamics")
        object.removeValue(forKey: "alert")
        object.removeValue(forKey: "recall")
        if let mirek = body["color_temperature"]?["mirek"] {
            object["color_temperature"] = ["mirek": mirek, "mirek_valid": true]
            if let value = mirek.double, let xy = HueColor.hexToXy(HueColor.mirekToHex(Int(value))) {
                object["color"] = ["xy": ["x": .number(xy.x), "y": .number(xy.y)]]
            }
        } else if body["color"] != nil {
            object["color_temperature"] = ["mirek_valid": false]
        }
        if let effect = body["effects"]?["effect"] {
            object["effects"] = ["status": effect]
        }
        if let effect = body["timed_effects"]?["effect"] {
            object["timed_effects"] = ["status": effect]
        }
        return .object(object)
    }

    // MARK: Tri

    private static func compare(_ a: String, _ b: String) -> ComparisonResult {
        a.compare(b, options: [.caseInsensitive], range: nil, locale: french)
    }

    private static func orderedByRoomThenName(_ roomA: String?, _ nameA: String, _ roomB: String?, _ nameB: String) -> Bool {
        switch (roomA, roomB) {
        case (nil, .some): return false
        case (.some, nil): return true
        case let (.some(a), .some(b)):
            let result = compare(a, b)
            if result != .orderedSame { return result == .orderedAscending }
        case (nil, nil):
            break
        }
        return compare(nameA, nameB) == .orderedAscending
    }
}

extension LightPatch {
    /// Commandes successives d'un même curseur : la plus récente l'emporte champ par champ.
    func merged(with newer: LightPatch) -> LightPatch {
        var result = self
        if let on = newer.on { result.on = on }
        if let brightness = newer.brightness { result.brightness = brightness }
        if let hex = newer.colorHex {
            result.colorHex = hex
            result.mirek = newer.mirek
        } else if let mirek = newer.mirek {
            result.mirek = mirek
            result.colorHex = nil
        }
        if let transition = newer.transitionMs { result.transitionMs = transition }
        return result
    }
}

/// Adresse saisie pour le pont : IPv4 ou nom d'hôte, sans schéma ni chemin.
enum HueHost {
    static func normalize(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://"] where value.hasPrefix(prefix) {
            value.removeFirst(prefix.count)
        }
        while value.hasSuffix("/") { value.removeLast() }
        guard !value.isEmpty, value.count <= 253 else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard value.unicodeScalars.allSatisfy(allowed.contains), !value.hasPrefix("."), !value.hasPrefix("-") else { return nil }
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        if parts.allSatisfy({ $0.allSatisfy(\.isNumber) }) {
            guard parts.count == 4, parts.allSatisfy({ part in Int(part).map { (0...255).contains($0) } ?? false }) else { return nil }
        }
        return value
    }
}
