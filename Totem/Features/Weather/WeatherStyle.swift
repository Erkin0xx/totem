import SwiftUI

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
