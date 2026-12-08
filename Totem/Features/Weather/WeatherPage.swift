import SwiftUI

/// Page Météo : maintenant, pluie dans l'heure, air et pollens, soleil, 12 heures, 7 jours.
/// Un second onglet montre le radar de pluie et la météo des destinations.
struct WeatherPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var retryNote: String?
    @State private var tab = WeatherTab.forecast

    var body: some View {
        TimelineView(.everyMinute) { context in
            let weather = services.weather
            let format = FrenchFormat(time: services.environment.time)
            PageScaffold(title: "Météo", mode: weather.mode) {
                trailing(weather: weather, now: context.date, format: format)
            } content: {
                if tab == .radar {
                    WeatherExtrasView()
                } else if let snapshot = weather.snapshot {
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: theme.space.section) {
                            HStack(alignment: .top, spacing: 16) {
                                CurrentWeatherCard(snapshot: snapshot, placeName: services.settings.value.weather.placeName,
                                                   format: format)
                                    .frame(width: 270)
                                RainCard(nowcast: weather.nowcast, now: context.date, format: format)
                                AirCard(airQuality: weather.airQuality)
                                    .frame(width: 220)
                                SunCard(today: snapshot.daily.first, tomorrow: snapshot.daily.dropFirst().first,
                                        sky: snapshot.sunsetSky, now: context.date, format: format)
                                    .frame(width: 140)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            HourlyCard(hours: snapshot.hourly, days: snapshot.daily, time: services.environment.time,
                                       format: format)
                            DailyCard(days: snapshot.daily, now: context.date, format: format)
                            attribution
                        }
                        .padding(.bottom, 8)
                    }
                    .scrollIndicators(.hidden)
                } else {
                    VStack(alignment: .leading, spacing: theme.space.section) {
                        switch weather.status {
                        case .failed(let message):
                            Card {
                                ErrorNote(message: "Météo indisponible. \(message)" + (retryNote.map { " \($0)." } ?? "")) {
                                    retry()
                                }
                            }
                        default:
                            Skeleton(height: 190)
                            Skeleton(height: 150)
                            Skeleton(height: 170)
                        }
                        Spacer()
                        attribution
                    }
                }
            }
        }
        .onChange(of: services.router.page) { _, page in
            if page != .weather { tab = .forecast }
        }
    }

    @ViewBuilder
    private func trailing(weather: any WeatherService, now: Date, format: FrenchFormat) -> some View {
        WeatherTabSwitch(tab: $tab)
        if let snapshot = weather.snapshot {
            let offline = WeatherFreshness.isOffline(status: weather.status, fetchedAt: snapshot.fetchedAt, now: now)
            HStack(spacing: 8) {
                if offline {
                    Image(systemName: "wifi.slash")
                        .foregroundStyle(theme.colors.warning)
                }
                Text(retryNote ?? WeatherFreshness.text(status: weather.status, fetchedAt: snapshot.fetchedAt, now: now,
                                                        format: format))
                    .font(TotemFont.status)
                    .foregroundStyle(offline ? theme.colors.warning : theme.colors.textMuted)
            }
            .accessibilityElement(children: .combine)
            Button {
                retry()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Actualiser la météo")
        }
    }

    private func retry() {
        retryNote = WeatherFreshness.retryText(retryAt: services.weather.retryAt, now: services.environment.clock.now)
        Task {
            await services.weather.refresh(force: true)
            try? await Task.sleep(for: .seconds(4))
            retryNote = nil
        }
    }

    private var attribution: some View {
        Text("Weather data by Open-Meteo.com")
            .font(TotemFont.caption)
            .foregroundStyle(theme.colors.textMuted)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}

// MARK: Cartes

private struct CurrentWeatherCard: View {
    @Environment(\.theme) private var theme
    let snapshot: WeatherSnapshot
    let placeName: String
    let format: FrenchFormat

    var body: some View {
        let current = snapshot.current
        Card {
            VStack(alignment: .leading, spacing: 10) {
                CardLabel(placeName)
                HStack(alignment: .center, spacing: 12) {
                    WeatherSymbol(code: current.weatherCode, isDay: current.isDay, size: 44)
                    Text(format.temperature(current.temperatureC))
                        .font(.system(size: 52, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(theme.colors.text)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(WeatherCode.label(current.weatherCode))
                            .font(TotemFont.tileName)
                            .foregroundStyle(theme.colors.text)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                        Text("Ressenti \(format.temperature(current.apparentC))")
                            .font(TotemFont.status)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                }
                Text("Vent \(Int(jsRound(current.windKmh))) km/h · Humidité \(format.percent(current.humidity))")
                    .font(TotemFont.status)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RainCard: View {
    @Environment(\.theme) private var theme
    let nowcast: RainNowcast?
    let now: Date
    let format: FrenchFormat

    /// Quarts d'heure de l'heure qui vient, quart en cours compris.
    private var slots: [RainSlot] {
        guard let nowcast else { return [] }
        return Array(nowcast.slots.filter { $0.end > now }.sorted { $0.start < $1.start }.prefix(5))
    }

    var body: some View {
        let outlook = RainOutlook.evaluate(nowcast, now: now)
        Card {
            VStack(alignment: .leading, spacing: 10) {
                CardLabel("Pluie dans l'heure")
                Text(outlook?.text(format: format) ?? "Pas de pluie prévue dans l'heure")
                    .font(TotemFont.sectionTitle)
                    .foregroundStyle(outlook == nil ? theme.colors.text : theme.colors.accent)
                    .fixedSize(horizontal: false, vertical: true)
                if !slots.isEmpty {
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(slots, id: \.start) { slot in
                            VStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(slot.precipitationMm >= RainOutlook.thresholdMm ? theme.colors.accent : theme.colors.surface3)
                                    .frame(height: barHeight(slot.precipitationMm))
                                Text(format.clock(slot.start))
                                    .font(TotemFont.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(theme.colors.textMuted)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(format.clock(slot.start)) : \(format.decimal(slot.precipitationMm)) mm")
                        }
                    }
                    .frame(height: 72, alignment: .bottom)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    /// 4 pt pour un quart d'heure sec, jusqu'à 48 pt à 2 mm et au-delà.
    private func barHeight(_ millimeters: Double) -> CGFloat {
        4 + 44 * CGFloat(min(1, max(0, millimeters) / 2))
    }
}

private struct AirCard: View {
    @Environment(\.theme) private var theme
    let airQuality: AirQuality?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                CardLabel("Qualité de l'air")
                if let air = airQuality, let aqi = air.europeanAqi {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(aqi)")
                            .font(.system(size: 34, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(theme.tint(air.level))
                        Text(air.level?.label ?? "")
                            .font(TotemFont.tileName)
                            .foregroundStyle(theme.colors.text)
                    }
                    .accessibilityElement(children: .combine)
                    CardLabel("Pollens")
                    let pollens = air.notablePollens.prefix(2)
                    if pollens.isEmpty {
                        Text(air.pollens.isEmpty ? "Pas de mesure" : "Rien à signaler")
                            .font(TotemFont.status)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                    ForEach(Array(pollens), id: \.kind) { pollen in
                        HStack {
                            Text(pollen.kind.label)
                                .font(TotemFont.bodyBold)
                                .foregroundStyle(theme.colors.text)
                            Spacer()
                            Text(pollen.risk.label)
                                .font(TotemFont.status)
                                .foregroundStyle(theme.tint(pollen.risk))
                        }
                        .accessibilityElement(children: .combine)
                    }
                } else {
                    Text("Indisponible pour l'instant")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct SunCard: View {
    @Environment(\.theme) private var theme
    let today: DayForecast?
    let tomorrow: DayForecast?
    let sky: SunsetSky?
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let day = WeatherWindow.displayedSun(now: now, today: today, tomorrow: tomorrow)
        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardLabel("Soleil")
                row(symbol: "sunrise.fill", label: "Lever", date: day?.sunrise)
                row(symbol: "sunset.fill", label: "Coucher", date: day?.sunset)
                SunsetSkyLine(sky: sky)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func row(symbol: String, label: String, date: Date?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .symbolRenderingMode(.multicolor)
                Text(label)
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
            }
            Text(date.map(format.clock) ?? "--")
                .font(TotemFont.pillValue)
                .foregroundStyle(theme.colors.text)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HourlyCard: View {
    @Environment(\.theme) private var theme
    let hours: [HourForecast]
    let days: [DayForecast]
    let time: TimeContext
    let format: FrenchFormat

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                CardLabel("Heure par heure")
                HStack(spacing: 0) {
                    ForEach(hours) { hour in
                        let isDay = hour.isDay ?? WeatherFreshness.isDaylight(at: hour.time, days: days, time: time)
                        VStack(spacing: 6) {
                            Text("\(time.wallClock(of: hour.time).hour) h")
                                .font(TotemFont.captionBold)
                                .monospacedDigit()
                                .foregroundStyle(theme.colors.textMuted)
                            WeatherSymbol(code: hour.weatherCode, isDay: isDay, size: 24)
                            Text(format.temperature(hour.temperatureC))
                                .font(TotemFont.tileName)
                                .monospacedDigit()
                                .foregroundStyle(theme.colors.text)
                            Text(hour.precipitationProbability.map { format.percent(Double($0)) } ?? " ")
                                .font(TotemFont.caption)
                                .monospacedDigit()
                                .foregroundStyle(theme.colors.accent)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(accessibility(hour))
                    }
                }
            }
        }
    }

    private func accessibility(_ hour: HourForecast) -> String {
        var text = "\(time.wallClock(of: hour.time).hour) heures, \(format.temperature(hour.temperatureC)), \(WeatherCode.label(hour.weatherCode))"
        if let probability = hour.precipitationProbability {
            text += ", pluie \(format.percent(Double(probability)))"
        }
        return text
    }
}

private struct DailyCard: View {
    @Environment(\.theme) private var theme
    let days: [DayForecast]
    let now: Date
    let format: FrenchFormat

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                CardLabel("7 jours")
                HStack(spacing: 0) {
                    ForEach(days) { day in
                        VStack(spacing: 6) {
                            Text(format.relativeDay(day.date, now: now, short: true))
                                .font(TotemFont.captionBold)
                                .foregroundStyle(theme.colors.textMuted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            WeatherSymbol(code: day.weatherCode, size: 26)
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(format.temperature(day.maxC))
                                    .font(TotemFont.tileName)
                                    .foregroundStyle(theme.colors.text)
                                Text(format.temperature(day.minC))
                                    .font(TotemFont.status)
                                    .foregroundStyle(theme.colors.textMuted)
                            }
                            .monospacedDigit()
                            Text(day.precipitationProbabilityMax.map { format.percent(Double($0)) } ?? " ")
                                .font(TotemFont.caption)
                                .monospacedDigit()
                                .foregroundStyle(theme.colors.accent)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(accessibility(day))
                    }
                }
            }
        }
    }

    private func accessibility(_ day: DayForecast) -> String {
        var text = "\(format.relativeDay(day.date, now: now)), \(WeatherCode.label(day.weatherCode)), "
            + "de \(format.temperature(day.minC)) à \(format.temperature(day.maxC))"
        if let probability = day.precipitationProbabilityMax {
            text += ", pluie \(format.percent(Double(probability)))"
        }
        return text
    }
}
