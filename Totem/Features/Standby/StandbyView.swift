import SwiftUI

/// Veille : horloge géante sur fond noir, prochain rendez-vous et météo. Un toucher ramène à l'accueil.
struct StandbyView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { context in
            let format = FrenchFormat(time: services.environment.time)
            VStack(spacing: 0) {
                Spacer()
                Text(format.longDate(context.date))
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                Text(format.clock(context.date))
                    .font(.system(size: 220, weight: .bold).monospacedDigit())
                    .tracking(-6)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer()
                HStack(alignment: .bottom, spacing: 24) {
                    StandbyNextEvent(now: context.date)
                    Spacer(minLength: 16)
                    StandbyWeather()
                }
            }
            .padding(.horizontal, 48)
            .padding(.bottom, 44)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Veille, il est \(format.clock(context.date)). Toucher pour revenir à l'accueil.")
            .accessibilityAddTraits(.isButton)
        }
        .background(Color.black.ignoresSafeArea())
        .contentShape(Rectangle())
        .onTapGesture { services.router.show(.home) }
    }
}

private struct StandbyNextEvent: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let now: Date

    var body: some View {
        let format = FrenchFormat(time: services.environment.time)
        if let event = StandbyRules.nextEvent(services.calendar.events, now: now) {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(hexString: event.colorHex) ?? theme.colors.accent)
                    .frame(width: 6, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(format.eventWhen(start: event.start, end: event.end, isAllDay: event.isAllDay, now: now))
                        .font(.system(size: 18, weight: .semibold).monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                    Text(event.title)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(1)
                }
            }
        } else {
            Text("Rien de prévu d'ici demain midi")
                .font(.system(size: 20))
                .foregroundStyle(theme.colors.textMuted)
        }
    }
}

private struct StandbyWeather: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let weather = services.weather
        let format = FrenchFormat(time: services.environment.time)
        if let current = weather.snapshot?.current {
            HStack(spacing: 14) {
                Image(systemName: WeatherCode.symbol(current.weatherCode, isDay: current.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 44))
                    .accessibilityHidden(true)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(format.temperature(current.temperatureC))
                        .font(.system(size: 44, weight: .semibold).monospacedDigit())
                        .foregroundStyle(theme.colors.text)
                    Text(detail(weather, format: format))
                        .font(.system(size: 18))
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
        }
    }

    private func detail(_ weather: any WeatherService, format: FrenchFormat) -> String {
        guard let today = weather.today else { return WeatherCode.label(weather.snapshot?.current.weatherCode ?? 0) }
        return "\(WeatherCode.label(weather.snapshot?.current.weatherCode ?? today.weatherCode)), \(format.temperature(today.minC)) à \(format.temperature(today.maxC))"
    }
}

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
