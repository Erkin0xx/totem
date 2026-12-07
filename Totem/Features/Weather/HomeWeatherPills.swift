import SwiftUI

/// En-tête de l'accueil : température et ciel, pluie dans l'heure quand il y en a, qualité de l'air.
/// Un toucher ouvre la page Météo.
struct HomeWeatherPills: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var retryNote: String?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let weather = services.weather
            let format = FrenchFormat(time: services.environment.time)
            HStack(spacing: 10) {
                if let snapshot = weather.snapshot {
                    let offline = WeatherFreshness.isOffline(status: weather.status, fetchedAt: snapshot.fetchedAt,
                                                             now: context.date)
                    Button { open() } label: {
                        InfoPill(caption: offline ? "Hors ligne \(format.clock(snapshot.fetchedAt))" : "Météo",
                                 value: format.temperature(snapshot.current.temperatureC),
                                 detail: WeatherCode.label(snapshot.current.weatherCode),
                                 systemImage: WeatherCode.symbol(snapshot.current.weatherCode,
                                                                 isDay: snapshot.current.isDay))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Météo : \(format.temperature(snapshot.current.temperatureC)), \(WeatherCode.label(snapshot.current.weatherCode))\(offline ? ", hors ligne" : "")")
                    .accessibilityHint("Ouvre la page Météo")
                } else if case .failed = weather.status {
                    Button {
                        retryNote = WeatherFreshness.retryText(retryAt: weather.retryAt, now: services.environment.clock.now)
                        Task {
                            await services.weather.refresh(force: true)
                            try? await Task.sleep(for: .seconds(4))
                            retryNote = nil
                        }
                    } label: {
                        InfoPill(caption: "Météo", value: "--", detail: retryNote ?? "Réessayer")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Météo indisponible, réessayer")
                } else {
                    InfoPill(caption: "Météo", value: "--", detail: "Chargement")
                }

                if let rain = RainOutlook.evaluate(weather.nowcast, now: context.date) {
                    Button { open() } label: {
                        InfoPill(caption: "Pluie", value: rain.shortText,
                                 detail: rain == .ongoing ? "maintenant" : "dans l'heure",
                                 systemImage: "umbrella.fill", valueTint: theme.colors.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(rain.text)
                }

                if let air = weather.airQuality, let aqi = air.europeanAqi {
                    Button { open() } label: {
                        InfoPill(caption: "Air", value: "\(aqi)", detail: air.level?.label,
                                 valueTint: theme.tint(air.level))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Qualité de l'air : \(aqi), \(air.level?.label ?? "inconnue")")
                }
            }
            .fixedSize()
        }
    }

    private func open() {
        services.router.show(.weather)
    }
}
