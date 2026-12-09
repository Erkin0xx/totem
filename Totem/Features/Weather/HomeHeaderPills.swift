import SwiftUI

/// Pastilles d'information de l'en-tête de l'accueil, dans l'ordre de `HomeHeaderRules` (quatre au plus) : ciel,
/// température, maximum et minimum ; pluie avec son heure de début, seulement quand il va pleuvoir dans l'heure ;
/// la pastille contextuelle ; puis celle des cartes repliées, que fournit l'accueil. Un toucher sur une pastille
/// météo ouvre la page Météo.
struct HomeHeaderPills<Folded: View>: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    var context: HomeContextPill?
    var foldedCount = 0
    @ViewBuilder var folded: (Int) -> Folded

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let weather = services.weather
            let time = services.environment.time
            let format = FrenchFormat(time: time)
            let pills = HomeHeaderRules.pills(rain: RainOutlook.evaluate(weather.nowcast, now: timeline.date),
                                              context: context, foldedCount: foldedCount)
            HStack(spacing: theme.space.grid) {
                ForEach(pills, id: \.self) { pill in
                    switch pill {
                    case .weather:
                        weatherPill(weather, now: timeline.date, format: format, time: time)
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
                    case .context(let context):
                        HomeContextPillView(pill: context, now: timeline.date)
                    case .folded(let count):
                        folded(count)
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

/// Pastille contextuelle : une phrase, un picto. Les bacs se marquent « sortis » d'un toucher ; un rendez-vous
/// ouvre l'agenda (page Quotidien).
private struct HomeContextPillView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let pill: HomeContextPill
    let now: Date

    var body: some View {
        let format = FrenchFormat(time: services.environment.time)
        let content = self.content(format: format)
        Button(action: action) {
            HStack(spacing: theme.space.iconGap) {
                Image(systemName: content.symbol)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(content.tint)
                Text(content.text)
                    .font(TotemFont.bodyStrong)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, theme.space.cardPaddingCompact)
            .frame(minWidth: 64, maxWidth: 340, minHeight: 64, maxHeight: 64)
            .glass(RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous))
        }
        .buttonStyle(GlassPressStyle(shape: RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.text)
        .accessibilityHint(hint)
    }

    private struct Content {
        var symbol: String
        var tint: Color
        var text: String
    }

    private func content(format: FrenchFormat) -> Content {
        switch pill {
        case .bins(let reminder):
            let tint = reminder.rules.count == 1 ? Color(hexString: reminder.rules[0].colorHex) : nil
            return Content(symbol: "trash.fill", tint: tint ?? theme.colors.text,
                           text: "\(reminder.title) à sortir")
        case .soon(let title, let start):
            return Content(symbol: "calendar", tint: theme.colors.textMuted,
                           text: "\(format.clock(start)) \(title)")
        case .wake(let alarm):
            return Content(symbol: "alarm.fill", tint: theme.colors.textMuted,
                           text: "Réveil \(WakeAlarmRules.timeText(alarm))")
        case .morning(let title, let start):
            let day = services.environment.time.isSameDay(start, now) ? "" : "Demain "
            return Content(symbol: "sunrise.fill", tint: theme.colors.textMuted,
                           text: "\(day)\(format.clock(start)) \(title)")
        }
    }

    private var hint: String {
        switch pill {
        case .bins: "Marque les bacs comme sortis"
        case .wake: "Ouvre les réveils de demain"
        case .soon, .morning: "Ouvre la page Quotidien"
        }
    }

    private func action() {
        let time = services.environment.time
        switch pill {
        case .bins(let reminder):
            let bins = services.settings.value.bins
            services.settings.value.bins.doneCollectionDays =
                BinRules.markingDone(reminder.collectionDay, in: bins, now: now, time: time)
        case .wake:
            services.router.present(.wakeAlarms)
        case .soon, .morning:
            services.router.show(.life)
        }
    }
}
