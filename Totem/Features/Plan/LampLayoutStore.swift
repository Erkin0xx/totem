import Foundation

/// Positions des lampes, lues et écrites dans le stockage local (clé `lamp-positions`).
@MainActor
@Observable
final class LampLayoutStore {
    private(set) var layout = LampLayout()
    @ObservationIgnored private var store: (any LocalStore)?

    func load(from store: any LocalStore) {
        guard self.store == nil else { return }
        self.store = store
        layout = LampLayout(positions: store.load([LampPosition].self, key: LampLayout.storeKey) ?? [])
    }

    func place(_ light: Light, x: Double, y: Double) {
        layout.place(light, x: x, y: y)
        persist()
    }

    /// Démo : pose les lampes factices au premier affichage du plan.
    func seedIfEmpty(_ defaults: [LampPosition]) {
        guard !defaults.contains(where: { layout.position(of: $0.hueId) != nil }) else { return }
        layout.seed(defaults)
        persist()
    }

    func remove(_ lightId: Light.ID) {
        layout.remove(lightId)
        persist()
    }

    func refreshNames(from lights: [Light]) {
        var next = layout
        next.refreshNames(from: lights)
        guard next != layout else { return }
        layout = next
        persist()
    }

    private func persist() {
        do {
            try store?.save(layout.positions, key: LampLayout.storeKey)
        } catch {
            Log.hue.error("Positions des lampes non enregistrées : \(error.localizedDescription, privacy: .public)")
        }
    }
}
