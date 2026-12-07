import SwiftUI

/// Provisoire (socle) : le lot Météo et agenda construit la page complète.
struct WeatherPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let weather = services.weather
        let format = FrenchFormat(time: services.environment.time)
        let now = services.environment.clock.now
        PageScaffold(title: "Météo", mode: weather.mode) {
            VStack(alignment: .leading, spacing: theme.space.section) {
                if let snapshot = weather.snapshot {
                    Card {
                        HStack(spacing: 16) {
                            ForEach(snapshot.daily) { day in
                                VStack(spacing: 6) {
                                    Text(format.relativeDay(day.date, now: now, short: true))
                                        .font(TotemFont.captionBold)
                                        .foregroundStyle(theme.colors.textMuted)
                                    Image(systemName: WeatherCode.symbol(day.weatherCode, isDay: true))
                                        .symbolRenderingMode(.multicolor)
                                        .font(.system(size: 26))
                                    Text("\(format.temperature(day.minC)) / \(format.temperature(day.maxC))")
                                        .font(TotemFont.bodyBold)
                                        .monospacedDigit()
                                        .foregroundStyle(theme.colors.text)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
                Spacer()
                Text("Weather data by Open-Meteo.com")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
            }
        }
    }
}
