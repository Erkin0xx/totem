import Foundation

/// Positions des lampes sur le plan, une seule par lampe, en mètres depuis le coin de l'entrée.
struct LampLayout: Equatable, Sendable {
    static let storeKey = "lamp-positions"
    static let bounds = 0.0...50.0

    private(set) var positions: [LampPosition]

    init(positions: [LampPosition] = []) {
        var seen = Set<String>()
        var unique: [LampPosition] = []
        for position in positions.reversed() where seen.insert(position.hueId).inserted {
            unique.append(Self.normalized(position))
        }
        self.positions = unique.reversed()
    }

    func position(of lightId: Light.ID) -> LampPosition? {
        positions.first { $0.hueId == lightId }
    }

    /// Place ou déplace une lampe ; coordonnées arrondies au centimètre et bornées.
    mutating func place(_ light: Light, x: Double, y: Double) {
        let position = Self.normalized(LampPosition(hueId: light.id, name: light.name, room: light.roomName ?? "", x: x, y: y))
        if let index = positions.firstIndex(where: { $0.hueId == light.id }) {
            positions[index] = position
        } else {
            positions.append(position)
        }
    }

    /// Ajoute les positions absentes, sans toucher à celles déjà enregistrées.
    mutating func seed(_ defaults: [LampPosition]) {
        for position in defaults where self.position(of: position.hueId) == nil {
            positions.append(Self.normalized(position))
        }
    }

    mutating func remove(_ lightId: Light.ID) {
        positions.removeAll { $0.hueId == lightId }
    }

    /// Lampes connues du pont sans position : la réserve à placer.
    func unplaced(_ lights: [Light]) -> [Light] {
        let placed = Set(positions.map(\.hueId))
        return lights.filter { !placed.contains($0.id) }
    }

    /// Met à jour noms et pièces mémorisés quand le pont les a changés.
    mutating func refreshNames(from lights: [Light]) {
        for index in positions.indices {
            guard let light = lights.first(where: { $0.id == positions[index].hueId }) else { continue }
            positions[index].name = light.name
            positions[index].room = light.roomName ?? ""
        }
    }

    /// Emplacement libre proposé pour une lampe sortie de la réserve : au centre, décalé si occupé.
    func freeSpot(width: Double, depth: Double) -> (x: Double, y: Double) {
        let center = (x: width / 2, y: depth / 2)
        for step in 0..<20 {
            let candidate = (x: center.x + Double(step % 5) * 0.8 - 1.6, y: center.y + Double(step / 5) * 0.8 - 1.2)
            let taken = positions.contains { abs($0.x - candidate.x) < 0.5 && abs($0.y - candidate.y) < 0.5 }
            if !taken { return (Self.clamp(candidate.x, max: width), Self.clamp(candidate.y, max: depth)) }
        }
        return center
    }

    /// Où écrire le nom de chaque pièce : au milieu de ses lampes, à hauteur de la plus haute. Seules comptent les lampes
    /// encore connues (`present`) : une position laissée par la démo ne s'affiche pas avec le vrai pont.
    func roomLabels(present: Set<String>? = nil) -> [PlanRoomLabel] {
        let shown = positions.filter { !$0.room.isEmpty && (present?.contains($0.hueId) ?? true) }
        let groups = Dictionary(grouping: shown, by: \.room)
        return groups.map { room, members in
            let x = members.map(\.x).reduce(0, +) / Double(members.count)
            let y = members.map(\.y).min() ?? 0
            return PlanRoomLabel(room: room, x: x, y: y)
        }
        .sorted { $0.room < $1.room }
    }

    static func round2(_ value: Double) -> Double {
        jsRound(value * 100) / 100
    }

    private static func clamp(_ value: Double, max upper: Double) -> Double {
        min(min(bounds.upperBound, upper), max(bounds.lowerBound, value))
    }

    private static func normalized(_ position: LampPosition) -> LampPosition {
        var result = position
        result.x = round2(min(bounds.upperBound, max(bounds.lowerBound, position.x.isFinite ? position.x : 0)))
        result.y = round2(min(bounds.upperBound, max(bounds.lowerBound, position.y.isFinite ? position.y : 0)))
        return result
    }
}

struct PlanRoomLabel: Identifiable, Hashable, Sendable {
    var room: String
    var x: Double
    var y: Double
    var id: String { room }
}
