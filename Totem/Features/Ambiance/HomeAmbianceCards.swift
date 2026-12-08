import SwiftUI

/// Carte du matin, colonne de droite : le temps de la journée, le parapluie s'il faut, l'heure du coucher.
struct HomeTodayCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { context in
            let weather = services.weather
            let time = services.environment.time
            if let snapshot = weather.snapshot, let today = snapshot.daily.first(where: { time.isSameDay($0.date, context.date) }) {
                let format = FrenchFormat(time: time)
                let rain = ArrivalDepartureRules.rainNote(now: context.date,
                                                          threshold: services.settings.value.automations.rainThresholdPercent,
                                                          weather: snapshot, nowcast: weather.nowcast, time: time)
                Button { services.router.show(.weather) } label: {
                    Card(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                CardLabel("Aujourd'hui")
                                Spacer(minLength: 8)
                                if let sunset = today.sunset {
                                    Label(format.clock(sunset), systemImage: "sunset.fill")
                                        .font(TotemFont.captionBold)
                                        .foregroundStyle(theme.colors.textMuted)
                                        .accessibilityLabel("Coucher du soleil à \(format.clock(sunset))")
                                }
                            }
                            HStack(spacing: 12) {
                                Image(systemName: WeatherCode.symbol(today.weatherCode, isDay: true))
                                    .symbolRenderingMode(.multicolor)
                                    .font(.system(size: 30))
                                    .frame(width: 40)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text("\(format.temperature(today.minC)) à \(format.temperature(today.maxC))")
                                        .font(TotemFont.sectionTitle.monospacedDigit())
                                        .foregroundStyle(theme.colors.text)
                                    Text(WeatherCode.label(today.weatherCode))
                                        .font(TotemFont.status)
                                        .foregroundStyle(theme.colors.textMuted)
                                }
                            }
                            Label(rain.map { "Parapluie : \($0)" } ?? "Pas de pluie annoncée",
                                  systemImage: rain == nil ? "checkmark.circle" : "umbrella.fill")
                                .font(TotemFont.bodyBold)
                                .foregroundStyle(rain == nil ? theme.colors.textMuted : theme.colors.accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Ouvre la page Météo")
            }
        }
    }
}

/// Ciel du soir sur l'accueil, de trois heures avant le coucher à une demi-heure après.
struct HomeSunsetCard: View {
    static let leadTime: TimeInterval = 3 * 3600

    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { context in
            if let sky = services.weather.snapshot?.sunsetSky,
               context.date >= sky.sunset.addingTimeInterval(-Self.leadTime),
               context.date < sky.sunset.addingTimeInterval(SunsetSkyRules.afterglow) {
                let format = FrenchFormat(time: services.environment.time)
                Card(padding: 16) {
                    HStack(spacing: 14) {
                        Image(systemName: "sunset.fill")
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 28))
                            .frame(width: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            CardLabel(context.date < sky.sunset ? "Ciel du soir, coucher à \(format.clock(sky.sunset))"
                                                                : "Ciel du soir, couché à \(format.clock(sky.sunset))")
                            Text(sky.quality.headline)
                                .font(TotemFont.tileName)
                                .foregroundStyle(theme.colors.text)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Text(sky.detail)
                                .font(TotemFont.status)
                                .foregroundStyle(theme.colors.textMuted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Ligne du ciel du soir pour la carte Soleil de la page Météo.
struct SunsetSkyLine: View {
    @Environment(\.theme) private var theme
    let sky: SunsetSky?

    var body: some View {
        if let sky {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ciel du soir")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
                Text(sky.quality.label)
                    .font(TotemFont.tileName)
                    .foregroundStyle(sky.quality >= .nice ? theme.colors.accent : theme.colors.text)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Ciel du soir : \(sky.quality.label), \(sky.detail)")
        }
    }
}
