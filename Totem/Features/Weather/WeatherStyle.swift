import SwiftUI

extension Theme {
    /// Picto de l'air (accueil et page Météo) : il n'apparaît qu'à partir de « Moyen », donc jamais en vert.
    func homeTint(_ level: AirQualityLevel) -> Color {
        switch level {
        case .good, .fair, .moderate: colors.warning
        case .poor, .veryPoor, .extremelyPoor: colors.danger
        }
    }

    func tint(_ risk: PollenRisk) -> Color {
        switch risk {
        case .none, .low: colors.textMuted
        case .moderate: colors.warning
        case .high: colors.danger
        }
    }
}

/// Symbole météo en couleurs système (soleil jaune, pluie bleue), lisible sur fond noir.
struct WeatherSymbol: View {
    let code: Int
    var isDay = true
    var size: CGFloat = 26

    var body: some View {
        Image(systemName: WeatherCode.symbol(code, isDay: isDay))
            .symbolRenderingMode(.multicolor)
            .font(.system(size: size))
            .frame(height: size * 1.15)
            .accessibilityLabel(WeatherCode.label(code))
    }
}
