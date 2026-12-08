import SwiftUI

/// Pastilles de l'en-tête de l'accueil, dans l'ordre de `HomeHeaderRules` (quatre au plus) : ciel, température,
/// maximum et minimum ; pluie avec son heure de début, seulement quand il va pleuvoir dans l'heure ; air et pollen
/// réunis dans une pastille, seulement à partir d'un niveau gênant ; puis la pastille des cartes repliées, que
/// fournit l'accueil. Un toucher sur une pastille météo ouvre la page Météo.
struct HomeHeaderPills<Folded: View>: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    var foldedCount = 0
    @ViewBuilder var folded: (Int) -> Folded

    var body: some View {
        TimelineView(.everyMinute) { context in
            let weather = services.weather
            let time = services.environment.time
            let format = FrenchFormat(time: time)
            let alert = HomeHeaderRules.airAlert(air: HomeAirBadges.air(weather.airQuality),
                                                 pollen: HomeAirBadges.pollen(weather.airQuality))
            let pills = HomeHeaderRules.pills(rain: RainOutlook.evaluate(weather.nowcast, now: context.date),
                                              air: alert, foldedCount: foldedCount)
            HStack(spacing: theme.space.grid) {
                ForEach(pills, id: \.self) { pill in
                    switch pill {
                    case .weather:
                        weatherPill(weather, now: context.date, format: format, time: time)
                    case .rain(let rain):
                        self.pill(label: rain.text(format: format)) {
                            switch rain {
                            case .ongoing:
                                InfoPill(value: "maintenant", systemImage: "umbrella.fill", symbolTint: theme.colors.text,
                                         compactValue: true)
                            case .startsAt(let start):
                                InfoPill(value: format.clock(start), systemImage: "umbrella.fill",
                                         symbolTint: theme.colors.text)
                            }
                        }
                    case .air(let alert):
                        self.pill(label: spoken(alert)) {
                            HomeAirPill(alert: alert)
                        }
                    case .folded(let count):
                        folded(count)
                    }
                }
            }
            .fixedSize()
        }
    }

    private func spoken(_ alert: HomeAirAlert) -> String {
        var parts: [String] = []
        if let air = alert.air { parts.append("Qualité de l'air : \(air.label.lowercased())") }
        if let pollen = alert.pollen {
            parts.append("Pollen : \(pollen.kind.label.lowercased()), risque \(pollen.risk.label.lowercased())")
        }
        return parts.joined(separator: ". ")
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

/// Air et pollen dans une même pastille : un picto pour chacun, dans la couleur de son niveau ; le moins grave
/// reste neutre (`HomeHeaderRules.airAlert`), et la couleur peut céder au budget de l'écran.
private struct HomeAirPill: View {
    @Environment(\.theme) private var theme
    @Environment(\.allowedTones) private var allowedTones
    let alert: HomeAirAlert

    var body: some View {
        HStack(spacing: theme.space.iconGap) {
            if alert.air != nil {
                Image(systemName: "aqi.medium")
                    .foregroundStyle(theme.colors.color(alert.airTone, allowed: allowedTones,
                                                        neutral: theme.colors.textMuted))
            }
            if alert.pollen != nil {
                Image(systemName: "allergens")
                    .foregroundStyle(theme.colors.color(alert.pollenTone, allowed: allowedTones,
                                                        neutral: theme.colors.textMuted))
            }
        }
        .font(.system(size: 28, weight: .semibold))
        .padding(.horizontal, theme.space.cardPaddingCompact)
        .frame(minWidth: 64, minHeight: 64, maxHeight: 64)
        .glass(RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous))
        .fixedSize()
    }
}
