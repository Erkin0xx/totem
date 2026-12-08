import CoreLocation
import SwiftUI

/// Page Météo, en pictos et en chiffres : maintenant (ciel, température, maximum et minimum), pluie dans l'heure,
/// air et pollens seulement quand ils gênent, arc du soleil, 12 heures, 7 jours. Rien n'apparaît pour dire que tout
/// va bien. Un second onglet montre le radar de pluie et la météo des destinations.
struct WeatherPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var retryNote: String?
    @State private var tab = WeatherTab.initial
    @State private var geocodedPlace: String?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let weather = services.weather
            let format = FrenchFormat(time: services.environment.time)
            let settings = services.settings.value.weather
            let place = WeatherPlaceRules.label(placeName: settings.placeName, mode: weather.mode, geocoded: geocodedPlace)
            PageScaffold(title: "Météo", mode: weather.mode, subtitle: place) {
                trailing(weather: weather, now: context.date, format: format)
            } content: {
                if tab == .radar {
                    WeatherExtrasView()
                } else if let snapshot = weather.snapshot {
                    FlatGlassScrollView {
                        VStack(alignment: .leading, spacing: theme.space.gutter) {
                            topRow(snapshot: snapshot, weather: weather, now: context.date, format: format)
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
                            Skeleton(height: 150)
                            Skeleton(height: 140)
                            Skeleton(height: 150)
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
        .task(id: geocodingKey) { await geocodePlace() }
    }

    /// Le géocodage inverse ne sert que si aucun nom n'est saisi dans les Réglages, en mode réel.
    private var geocodingKey: Coordinates? {
        let settings = services.settings.value.weather
        guard services.weather.mode == .live, settings.placeName.nonEmptyTrimmed == nil else { return nil }
        return settings.coordinates
    }

    private func geocodePlace() async {
        guard let coordinates = geocodingKey else { return }
        let location = CLLocation(latitude: coordinates.latitude, longitude: coordinates.longitude)
        do {
            let marks = try await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "fr_FR"))
            guard let mark = marks.first else { return }
            geocodedPlace = WeatherPlaceRules.geocodedName(locality: mark.locality, subLocality: mark.subLocality,
                                                           administrativeArea: mark.administrativeArea)
        } catch is CancellationError {
        } catch {
            Log.weather.notice("Nom du lieu introuvable : \(error.localizedDescription, privacy: .public)")
        }
    }

    private func topRow(snapshot: WeatherSnapshot, weather: any WeatherService, now: Date, format: FrenchFormat) -> some View {
        let time = services.environment.time
        let rain = RainOutlook.evaluate(weather.nowcast, now: now)
        let air = HomeAirBadges.air(weather.airQuality)
        let pollens = HomeAirBadges.pollens(weather.airQuality)
        return HStack(alignment: .top, spacing: theme.space.gutter) {
            CurrentWeatherCard(current: snapshot.current,
                               today: snapshot.daily.first { time.isSameDay($0.date, now) },
                               format: format)
            if let rain {
                RainCard(outlook: rain, nowcast: weather.nowcast, now: now, format: format)
                    .frame(width: 280)
            }
            if air != nil || !pollens.isEmpty {
                VStack(spacing: theme.space.gutter) {
                    if let air {
                        AirCard(level: air, aqi: weather.airQuality?.europeanAqi)
                    }
                    if !pollens.isEmpty {
                        PollenCard(pollens: pollens)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            SunCard(today: snapshot.daily.first, tomorrow: snapshot.daily.dropFirst().first,
                    sky: snapshot.sunsetSky, now: now, format: format)
                .frame(width: 240)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Rien quand les données sont fraîches ; hors ligne, le picto et l'heure des données.
    @ViewBuilder
    private func trailing(weather: any WeatherService, now: Date, format: FrenchFormat) -> some View {
        WeatherTabSwitch(tab: $tab)
        if let snapshot = weather.snapshot {
            let offline = WeatherFreshness.isOffline(status: weather.status, fetchedAt: snapshot.fetchedAt, now: now)
            if let retryNote {
                Text(retryNote)
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
            } else if offline {
                HStack(spacing: theme.space.iconGap) {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.colors.textTertiary)
                    Text(format.clock(snapshot.fetchedAt))
                        .font(TotemFont.caption.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(WeatherFreshness.spokenText(status: weather.status, fetchedAt: snapshot.fetchedAt,
                                                                now: now, format: format))
            }
            Button {
                retry()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 22, weight: .semibold))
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
        // Mention exigée par la licence d'Open-Meteo (CC BY 4.0).
        Text("Weather data by Open-Meteo.com")
            .font(TotemFont.caption)
            .foregroundStyle(theme.colors.textTertiary)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}

// MARK: Cartes

/// Ciel, température en grand, maximum au-dessus du minimum ; si la place manque (grand froid, carte voisine
/// élargie par un indice à trois chiffres), maximum et minimum passent sous la valeur, sans rien réduire.
private struct CurrentWeatherCard: View {
    @Environment(\.theme) private var theme
    let current: CurrentWeather
    let today: DayForecast?
    let format: FrenchFormat

    var body: some View {
        Card {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: theme.space.grid) {
                    sky
                    value
                    if let today {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(format.temperature(today.maxC)).foregroundStyle(theme.colors.text)
                            Text(format.temperature(today.minC)).foregroundStyle(theme.colors.textMuted)
                        }
                        .font(TotemFont.body.monospacedDigit())
                        .lineLimit(1)
                        .fixedSize()
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: theme.space.grid) {
                        sky
                        value
                    }
                    if let today {
                        HStack(spacing: theme.space.iconGap) {
                            Text(format.temperature(today.maxC)).foregroundStyle(theme.colors.text)
                            Text(format.temperature(today.minC)).foregroundStyle(theme.colors.textMuted)
                        }
                        .font(TotemFont.body.monospacedDigit())
                        .lineLimit(1)
                        .fixedSize()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WeatherSpeech.current(temperatureC: current.temperatureC, code: current.weatherCode,
                                                  day: today, format: format))
    }

    private var sky: some View {
        WeatherSymbol(code: current.weatherCode, isDay: current.isDay, size: 44)
    }

    private var value: some View {
        Text(format.temperature(current.temperatureC))
            .font(theme.typography.display)
            .tracking(theme.typography.displayTracking)
            .foregroundStyle(theme.colors.text)
            .lineLimit(1)
            .fixedSize()
    }
}

/// Parapluie et heure de début, puis les quarts d'heure de l'heure qui vient. Absente s'il ne pleut pas.
private struct RainCard: View {
    @Environment(\.theme) private var theme
    let outlook: RainOutlook
    let nowcast: RainNowcast?
    let now: Date
    let format: FrenchFormat

    /// Quarts d'heure de l'heure qui vient, quart en cours compris.
    private var slots: [RainSlot] {
        guard let nowcast else { return [] }
        return Array(nowcast.slots.filter { $0.end > now }.sorted { $0.start < $1.start }.prefix(5))
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                HStack(spacing: theme.space.iconGap) {
                    Image(systemName: "umbrella.fill")
                        .font(.system(size: 28, weight: .semibold))
                    switch outlook {
                    case .ongoing:
                        Text("maintenant")
                            .font(TotemFont.body)
                    case .startsAt(let start):
                        Text(format.clock(start))
                            .font(theme.typography.value)
                            .tracking(theme.typography.valueTracking)
                    }
                }
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(outlook.text(format: format))
                if !slots.isEmpty {
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(slots, id: \.start) { slot in
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(slot.precipitationMm >= RainOutlook.thresholdMm ? theme.colors.text : theme.colors.surface3)
                                    .frame(height: barHeight(slot.precipitationMm))
                                Text(format.clock(slot.start))
                                    .font(TotemFont.caption.monospacedDigit())
                                    .foregroundStyle(theme.colors.textTertiary)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(WeatherSpeech.rainSlot(slot, format: format))
                        }
                    }
                    .frame(height: 64, alignment: .bottom)
                }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// 4 pt pour un quart d'heure sec, jusqu'à 44 pt à 2 mm et au-delà.
    private func barHeight(_ millimeters: Double) -> CGFloat {
        4 + 40 * CGFloat(min(1, max(0, millimeters) / 2))
    }
}

/// Picto de l'air coloré selon le niveau (à partir de « Moyen ») et l'indice européen.
private struct AirCard: View {
    @Environment(\.theme) private var theme
    let level: AirQualityLevel
    let aqi: Int?

    var body: some View {
        Card(padding: theme.space.cardPaddingCompact) {
            HStack(spacing: theme.space.iconGap) {
                Image(systemName: "aqi.medium")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(theme.airTint(level))
                if let aqi {
                    Text("\(aqi)")
                        .font(theme.typography.value)
                        .tracking(theme.typography.valueTracking)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(1)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WeatherSpeech.air(level, aqi: aqi))
    }
}

/// Feuille colorée selon le pollen le plus gênant (à partir d'un risque modéré), son nom dessous. Une feuille
/// plutôt que `allergens` de l'accueil : à 3 m, `allergens` se confond avec le picto de l'air. VoiceOver les nomme tous.
private struct PollenCard: View {
    @Environment(\.theme) private var theme
    let pollens: [PollenLevel]

    var body: some View {
        Card(padding: theme.space.cardPaddingCompact) {
            VStack(spacing: 4) {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(theme.tint(pollens.first?.risk ?? .moderate))
                if let top = pollens.first {
                    Text(top.kind.label)
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WeatherSpeech.pollens(pollens))
    }
}

/// Arc du soleil de l'accueil : lever, position actuelle, coucher ; la nuit, celui du lendemain en pointillé.
private struct SunCard: View {
    @Environment(\.theme) private var theme
    let today: DayForecast?
    let tomorrow: DayForecast?
    let sky: SunsetSky?
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let day = WeatherWindow.displayedSun(now: now, today: today, tomorrow: tomorrow)
        let sparkles = SunsetSparkle.isShown(sky: sky, displayedSunset: day?.sunset)
        Card {
            Group {
                if let sunrise = day?.sunrise, let sunset = day?.sunset {
                    SunArcView(sunrise: sunrise, sunset: sunset, now: now, format: format, emphasizesSunset: sparkles)
                } else {
                    Text("--")
                        .font(theme.typography.value)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if sparkles {
                    Image(systemName: "sparkles")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(theme.colors.text)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(day, sparkles: sparkles))
    }

    private func spoken(_ day: DayForecast?, sparkles: Bool) -> String {
        guard let day, let sunrise = day.sunrise, let sunset = day.sunset else { return "Lever et coucher du soleil inconnus" }
        return WeatherSpeech.sun(sunrise: sunrise, sunset: sunset, sunsetQuality: sparkles ? sky?.quality : nil,
                                 isTomorrow: day.date != today?.date, format: format)
    }
}

/// Douze heures : heure, ciel, température, et la probabilité de pluie seulement quand elle compte.
private struct HourlyCard: View {
    @Environment(\.theme) private var theme
    let hours: [HourForecast]
    let days: [DayForecast]
    let time: TimeContext
    let format: FrenchFormat

    var body: some View {
        Card {
            HStack(spacing: 0) {
                ForEach(hours) { hour in
                    let isDay = hour.isDay ?? WeatherFreshness.isDaylight(at: hour.time, days: days, time: time)
                    VStack(spacing: theme.space.iconGap) {
                        Text("\(time.wallClock(of: hour.time).hour) h")
                            .font(TotemFont.caption.monospacedDigit())
                            .foregroundStyle(theme.colors.textMuted)
                        WeatherSymbol(code: hour.weatherCode, isDay: isDay, size: 28)
                        Text(format.temperature(hour.temperatureC))
                            .font(theme.typography.title.monospacedDigit())
                            .foregroundStyle(theme.colors.text)
                        RainChanceLabel(probability: hour.precipitationProbability, format: format)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(WeatherSpeech.hour(hour, format: format))
                }
            }
        }
    }
}

/// Sept jours : jour, ciel, maximum et minimum, et la probabilité de pluie seulement quand elle compte.
private struct DailyCard: View {
    @Environment(\.theme) private var theme
    let days: [DayForecast]
    let now: Date
    let format: FrenchFormat

    var body: some View {
        Card {
            HStack(spacing: 0) {
                ForEach(days) { day in
                    VStack(spacing: theme.space.iconGap) {
                        Text(format.relativeDay(day.date, now: now, short: true))
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                        WeatherSymbol(code: day.weatherCode, size: 28)
                        HStack(alignment: .firstTextBaseline, spacing: theme.space.iconGap) {
                            Text(format.temperature(day.maxC))
                                .font(theme.typography.title)
                                .foregroundStyle(theme.colors.text)
                            Text(format.temperature(day.minC))
                                .font(TotemFont.body)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                        .monospacedDigit()
                        RainChanceLabel(probability: day.precipitationProbabilityMax, format: format)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(WeatherSpeech.day(day, now: now, format: format))
                }
            }
        }
    }
}

/// Goutte et probabilité ; la place reste réservée quand elle ne compte pas, pour aligner les colonnes.
private struct RainChanceLabel: View {
    @Environment(\.theme) private var theme
    let probability: Int?
    let format: FrenchFormat

    var body: some View {
        let chance = RainChance.shown(probability)
        HStack(spacing: 4) {
            Image(systemName: "drop.fill")
            Text(format.percent(Double(chance ?? 0)))
                .monospacedDigit()
        }
        .font(TotemFont.caption)
        .foregroundStyle(theme.colors.textMuted)
        .opacity(chance == nil ? 0 : 1)
    }
}
