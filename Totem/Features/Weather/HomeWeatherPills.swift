import SwiftUI

/// Provisoire (socle) : température, pluie dans l'heure, air. Le lot Météo et agenda la remplace.
struct HomeWeatherPills: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        let weather = services.weather
        let format = FrenchFormat(time: services.environment.time)
        HStack(spacing: 10) {
            if let snapshot = weather.snapshot {
                InfoPill(caption: "Météo",
                         value: format.temperature(snapshot.current.temperatureC),
                         detail: WeatherCode.label(snapshot.current.weatherCode),
                         systemImage: WeatherCode.symbol(snapshot.current.weatherCode, isDay: snapshot.current.isDay))
            } else {
                InfoPill(caption: "Météo", value: "--")
            }
            if let aqi = weather.airQuality?.europeanAqi {
                InfoPill(caption: "Air", value: "\(aqi)", detail: "Indice européen")
            }
        }
    }
}
