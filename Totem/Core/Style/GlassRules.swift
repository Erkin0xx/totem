import Foundation

/// Verre des cartes, choisi dans Réglages, Écran et style.
enum GlassChoice: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Dépoli, sauf si l'appareil réclame l'aplat (voir `GlassRules`).
    case automatic
    /// Flou d'arrière-plan et ombres, toujours.
    case frosted
    /// Aplat translucide, sans flou ni ombre.
    case flat

    var id: String { rawValue }

    var label: String {
        switch self {
        case .automatic: "Automatique"
        case .frosted: "Dépoli"
        case .flat: "Aplat"
        }
    }
}

/// Ce que l'appareil dit de sa capacité à flouter, lu par la vue racine.
struct GlassDeviceState: Equatable, Sendable {
    var reduceTransparency = false
    var lowPowerMode = false
    var thermalState: ProcessInfo.ThermalState = .nominal

    static let nominal = GlassDeviceState()
}

enum GlassRules {
    /// En Automatique, l'aplat remplace le flou quand l'utilisateur a demandé moins de transparence, en économie
    /// d'énergie, ou quand l'iPad chauffe : allumé jour et nuit au mur, c'est le vrai signal de surcharge.
    static func usesBlur(_ choice: GlassChoice, device: GlassDeviceState) -> Bool {
        switch choice {
        case .frosted: true
        case .flat: false
        case .automatic:
            !device.reduceTransparency && !device.lowPowerMode
                && device.thermalState != .serious && device.thermalState != .critical
        }
    }

    /// Un panneau ne floute que si le thème floute et qu'il ne défile pas : sur l'A10, chaque image du
    /// défilement recalculerait le flou de toutes les cartes visibles.
    static func panelBlurs(themeBlurs: Bool, isScrolling: Bool) -> Bool {
        themeBlurs && !isScrolling
    }
}
