import Foundation

/// Ligne de la liste « Placer les lampes ».
struct LampPlacementRow: Identifiable, Hashable, Sendable {
    var light: Light
    var isPlaced: Bool

    var id: Light.ID { light.id }
}

enum LampPlacementRules {
    /// Les lampes à placer d'abord, puis celles déjà sur le plan ; chaque groupe dans l'ordre du pont.
    static func rows(_ lights: [Light], layout: LampLayout) -> [LampPlacementRow] {
        let rows = lights.map { LampPlacementRow(light: $0, isPlaced: layout.position(of: $0.id) != nil) }
        return rows.filter { !$0.isPlaced } + rows.filter(\.isPlaced)
    }

    /// Couleur de la pastille d'une lampe : sa couleur réelle allumée, blanc chaud sans couleur ; nil éteinte.
    static func swatchHex(_ light: Light) -> String? {
        guard light.isOn, light.isReachable else { return nil }
        return light.colorHex ?? warmWhiteHex
    }

    /// Clignoter fait basculer le relais d'une prise et couperait l'appareil branché : seules les vraies lampes
    /// joignables clignotent, prise du chargeur exclue (même règle que `FireplaceRules.plan`).
    static func canBlink(_ light: Light, chargerId: Light.ID?) -> Bool {
        light.id != chargerId && light.isReachable
            && (light.supportsDimming || light.supportsColor || light.supportsTemperature)
    }

    /// Lampe en blanc sans couleur connue.
    static let warmWhiteHex = "#FFF1DC"
}
