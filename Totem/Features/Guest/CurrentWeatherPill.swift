import SwiftUI

/// Pastille météo seule, sans agenda : pour les écrans où l'agenda doit rester caché (Invité).
struct CurrentWeatherPill: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        let format = FrenchFormat(time: services.environment.time)
        if let current = services.weather.snapshot?.current {
            InfoPill(caption: "Météo",
                     value: format.temperature(current.temperatureC),
                     detail: WeatherCode.label(current.weatherCode),
                     systemImage: WeatherCode.symbol(current.weatherCode, isDay: current.isDay))
        }
    }
}
