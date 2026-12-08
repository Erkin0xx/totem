import SwiftUI

/// En-tête de l'accueil : ciel, température, maximum et minimum ; pluie avec son heure de début, seulement quand
/// il va pleuvoir dans l'heure ; air et pollen seulement à partir d'un niveau gênant. Un toucher ouvre la page Météo.
struct HomeWeatherPills: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { context in
            let weather = services.weather
            let time = services.environment.time
            let format = FrenchFormat(time: time)
            HStack(spacing: theme.space.grid) {
                weatherPill(weather, now: context.date, format: format, time: time)

                if let rain = RainOutlook.evaluate(weather.nowcast, now: context.date) {
                    pill(label: rain.text(format: format)) {
                        switch rain {
                        case .ongoing:
                            InfoPill(value: "maintenant", systemImage: "umbrella.fill", symbolTint: theme.colors.text,
                                     compactValue: true)
                        case .startsAt(let start):
                            InfoPill(value: format.clock(start), systemImage: "umbrella.fill", symbolTint: theme.colors.text)
                        }
                    }
                }

                if let level = HomeAirBadges.air(weather.airQuality) {
                    pill(label: "Qualité de l'air : \(level.label.lowercased())") {
                        InfoPill(value: "", systemImage: "aqi.medium", symbolTint: theme.homeTint(level))
                    }
                }

                if let pollen = HomeAirBadges.pollen(weather.airQuality) {
                    pill(label: "Pollen : \(pollen.kind.label.lowercased()), risque \(pollen.risk.label.lowercased())") {
                        InfoPill(value: "", systemImage: "allergens", symbolTint: theme.tint(pollen.risk))
                    }
                }
            }
            .fixedSize()
        }
    }

    @ViewBuilder
    private func weatherPill(_ weather: any WeatherService, now: Date, format: FrenchFormat, time: TimeContext) -> some View {
        if let snapshot = weather.snapshot {
            let offline = WeatherFreshness.isOffline(status: weather.status, fetchedAt: snapshot.fetchedAt, now: now)
            let today = snapshot.daily.first { time.isSameDay($0.date, now) }
            let temperature = format.temperature(snapshot.current.temperatureC)
            let sky = WeatherCode.label(snapshot.current.weatherCode)
            pill(label: spoken(temperature: temperature, sky: sky, today: today, offline: offline, format: format)) {
                InfoPill(value: temperature,
                         systemImage: WeatherCode.symbol(snapshot.current.weatherCode, isDay: snapshot.current.isDay),
                         valueTint: offline ? theme.colors.textMuted : nil,
                         range: today.map { (format.temperature($0.maxC), format.temperature($0.minC)) },
                         trailingSymbol: offline ? "wifi.slash" : nil)
            }
        } else if case .failed = weather.status {
            Button {
                Task { await services.weather.refresh(force: true) }
            } label: {
                InfoPill(value: "--", systemImage: "arrow.clockwise", symbolTint: theme.colors.textMuted)
            }
            .buttonStyle(GlassPressStyle(shape: pillShape))
            .accessibilityLabel("Météo indisponible, réessayer")
        } else {
            InfoPill(value: "--", systemImage: "cloud", symbolTint: theme.colors.textTertiary)
                .accessibilityLabel("Météo en chargement")
        }
    }

    private var pillShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous)
    }

    private func pill<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        Button { services.router.show(.weather) } label: { content() }
            .buttonStyle(GlassPressStyle(shape: pillShape))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityHint("Ouvre la page Météo")
    }

    private func spoken(temperature: String, sky: String, today: DayForecast?, offline: Bool,
                        format: FrenchFormat) -> String {
        var text = "Météo : \(temperature), \(sky.lowercased())"
        if let today {
            text += ", maximum \(format.temperature(today.maxC)), minimum \(format.temperature(today.minC))"
        }
        return text + (offline ? ", hors ligne" : "")
    }
}
