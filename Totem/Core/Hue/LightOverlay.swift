import Foundation

/// Réponse optimiste : l'état demandé s'affiche tout de suite, par-dessus l'état connu du pont.
///
/// Chaque modification d'une lampe reçoit un numéro de séquence et se cumule aux précédentes encore
/// en vol. Seule la réponse de la modification la plus récente lève la surcouche : une réponse plus
/// ancienne qui arrive en retard ne fait pas revenir l'affichage en arrière.
struct LightOverlay: Equatable, Sendable {
    private struct Entry: Equatable, Sendable {
        var sequence: Int
        var patch: LightPatch
    }

    private var entries: [Light.ID: Entry] = [:]
    private var nextSequence = 0

    init() {}

    var isEmpty: Bool { entries.isEmpty }

    func patch(for id: Light.ID) -> LightPatch? {
        entries[id]?.patch
    }

    /// Ajoute une modification ; renvoie son numéro.
    @discardableResult
    mutating func push(_ patch: LightPatch, for id: Light.ID) -> Int {
        nextSequence += 1
        let cumulated = entries[id].map { $0.patch.merged(with: patch) } ?? patch
        entries[id] = Entry(sequence: nextSequence, patch: cumulated)
        return nextSequence
    }

    /// Réponse reçue (succès ou échec) : lève la surcouche seulement si c'est la plus récente.
    @discardableResult
    mutating func settle(_ id: Light.ID, sequence: Int) -> Bool {
        guard entries[id]?.sequence == sequence else { return false }
        entries.removeValue(forKey: id)
        return true
    }

    mutating func removeAll() {
        entries.removeAll()
    }

    func apply(to lights: [Light]) -> [Light] {
        guard !entries.isEmpty else { return lights }
        return lights.map { light in
            guard let patch = entries[light.id]?.patch else { return light }
            return HueMapping.applyLightPatch(patch, to: light)
        }
    }
}

enum HueSelection {
    /// Lampe ou pièce choisie, sinon la première allumée, sinon la première, sinon nil.
    static func pick<Item: Identifiable>(_ selectedId: Item.ID?, in items: [Item], isOn: (Item) -> Bool) -> Item? {
        if let selectedId, let selected = items.first(where: { $0.id == selectedId }) { return selected }
        return items.first(where: isOn) ?? items.first
    }

    /// Pièces de l'accueil : celles choisies dans les Réglages, dans leur ordre, sinon toutes.
    static func homeRooms(_ rooms: [Room], chosen ids: [Room.ID]) -> [Room] {
        let chosen = ids.compactMap { id in rooms.first { $0.id == id } }
        return chosen.isEmpty ? rooms : chosen
    }

    static func homeScenes(_ scenes: [HueScene], chosen ids: [HueScene.ID]) -> [HueScene] {
        let chosen = ids.compactMap { id in scenes.first { $0.id == id } }
        return chosen.isEmpty ? scenes : chosen
    }

    /// Luminosité affichée pour une pièce : moyenne des lampes allumées qui varient, sinon des lampes qui varient.
    static func roomBrightness(_ lights: [Light]) -> Int? {
        let dimmable = lights.filter(\.supportsDimming)
        let source = dimmable.contains(where: \.isOn) ? dimmable.filter(\.isOn) : dimmable
        guard !source.isEmpty else { return nil }
        return Int(jsRound(Double(source.map(\.brightness).reduce(0, +)) / Double(source.count)))
    }
}
