import SwiftUI

/// Pastille météo seule, sans action : pour l'écran Invité, d'où rien ne doit mener à une page d'Erki
/// (la pastille de l'accueil ouvre la page Météo). Ciel, température, maximum et minimum du jour.
struct CurrentWeatherPill: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        TimelineView(.everyMinute) { context in
            let time = services.environment.time
            let format = FrenchFormat(time: time)
            if let snapshot = services.weather.snapshot {
                let current = snapshot.current
                let today = snapshot.daily.first { time.isSameDay($0.date, context.date) }
                InfoPill(caption: "Météo",
                         value: format.temperature(current.temperatureC),
                         systemImage: WeatherCode.symbol(current.weatherCode, isDay: current.isDay),
                         range: today.map { (format.temperature($0.maxC), format.temperature($0.minC)) })
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spoken(current, today: today, format: format))
            }
        }
    }

    private func spoken(_ current: CurrentWeather, today: DayForecast?, format: FrenchFormat) -> String {
        var text = "Météo : \(WeatherCode.label(current.weatherCode)), \(format.temperature(current.temperatureC))"
        if let today {
            text += ", maximum \(format.temperature(today.maxC)), minimum \(format.temperature(today.minC))"
        }
        return text
    }
}
