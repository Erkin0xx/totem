import Foundation

/// Plan d'extinction générale : quels groupes et quelles lampes commander, sans jamais toucher
/// la prise du chargeur de l'iPad.
struct HueOffPlan: Equatable {
    struct GroupCommand: Equatable {
        var groupId: String
        var memberIds: [Light.ID]
    }

    var groups: [GroupCommand] = []
    var lightIds: [Light.ID] = []

    var isEmpty: Bool { groups.isEmpty && lightIds.isEmpty }

    /// Durée d'envoi : les deux files partent en parallèle, chacune à sa cadence.
    var duration: TimeInterval {
        let groupTime = Double(max(0, groups.count - 1)) * HueCadence.group
        let lightTime = Double(max(0, lightIds.count - 1)) * HueCadence.light
        return max(groupTime, lightTime)
    }

    var requestCount: Int { groups.count + lightIds.count }

    static func make(lights: [Light], rooms: [Room], chargerId: Light.ID?, homeGroupId: String?) -> HueOffPlan {
        let charger = lights.first { $0.id == chargerId && $0.isOn }
        if charger == nil, let homeGroupId {
            guard lights.contains(where: \.isOn) else { return HueOffPlan() }
            return HueOffPlan(groups: [GroupCommand(groupId: homeGroupId, memberIds: lights.map(\.id))])
        }
        let targets = lights.filter { $0.isOn && $0.id != charger?.id }
        let byLight = HueOffPlan(lightIds: targets.map(\.id))

        var byRoom = HueOffPlan()
        for room in rooms {
            let members = lights.filter { $0.roomId == room.id }
            let toTurnOff = members.filter { $0.isOn && $0.id != charger?.id }
            guard !toTurnOff.isEmpty else { continue }
            let holdsCharger = members.contains { $0.id == charger?.id }
            if !holdsCharger, let groupId = room.groupedLightId {
                byRoom.groups.append(GroupCommand(groupId: groupId, memberIds: members.map(\.id)))
            } else {
                byRoom.lightIds += toTurnOff.map(\.id)
            }
        }
        let roomIds = Set(rooms.map(\.id))
        byRoom.lightIds += targets.filter { $0.roomId.map { !roomIds.contains($0) } ?? true }.map(\.id)

        // Le plus court l'emporte ; à égalité, le moins de requêtes.
        let gap = byLight.duration - byRoom.duration
        if gap < -1e-9 { return byLight }
        if abs(gap) <= 1e-9, byLight.requestCount < byRoom.requestCount { return byLight }
        return byRoom
    }
}
