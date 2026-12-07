import SwiftUI

/// Bonne nuit : étapes de la routine et résumé du lendemain, puis écran sombre.
struct GoodNightView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        if let handler = GoodNightModeHandler.current(services) {
            content(handler)
        } else {
            Button("Fermer") { services.router.dismiss(.goodNight) }
                .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
        }
    }

    @ViewBuilder
    private func content(_ handler: GoodNightModeHandler) -> some View {
        let routine = handler.routine
        if routine.phase == .dark {
            Color.black
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { handler.wakeBriefly() }
                .accessibilityLabel("Bonne nuit. Toucher pour afficher l'heure.")
                .accessibilityAddTraits(.isButton)
        } else {
            HStack(alignment: .top, spacing: 40) {
                VStack(alignment: .leading, spacing: 28) {
                    GoodNightClock(isAwake: routine.phase == .awake)
                    if routine.phase != .awake {
                        GoodNightSteps(routine: routine)
                    }
                    Spacer(minLength: 0)
                    actions(handler, routine: routine)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                NightSummaryCard(summary: routine.summary)
                    .frame(width: 420)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 40)
            .contentShape(Rectangle())
            .onTapGesture {
                if routine.phase == .awake { handler.wakeBriefly() }
            }
        }
    }

    private func actions(_ handler: GoodNightModeHandler, routine: GoodNightRoutine) -> some View {
        HStack(spacing: 14) {
            Button("Écran sombre") { handler.goDark() }
                .buttonStyle(PrimaryButtonStyle(minHeight: theme.space.minTouch))
            Button(routine.phase == .awake ? "Terminer la nuit" : "Annuler") {
                Task { try? await services.modes.deactivate(.goodNight) }
            }
            .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
        }
    }
}

private struct GoodNightClock: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let isAwake: Bool

    var body: some View {
        TimelineView(.everyMinute) { context in
            let format = FrenchFormat(time: services.environment.time)
            VStack(alignment: .leading, spacing: 4) {
                Text(isAwake ? format.longDate(context.date) : "Bonne nuit")
                    .font(.system(size: isAwake ? 22 : 48, weight: .bold))
                    .foregroundStyle(isAwake ? theme.colors.textMuted : theme.colors.text)
                    .accessibilityAddTraits(.isHeader)
                Text(format.clock(context.date))
                    .font(.system(size: isAwake ? 150 : 64, weight: .bold).monospacedDigit())
                    .tracking(-2)
                    .foregroundStyle(isAwake ? theme.colors.textMuted : theme.colors.text)
                    .accessibilityLabel("Il est \(format.clock(context.date))")
            }
        }
    }
}

private struct GoodNightSteps: View {
    @Environment(\.theme) private var theme
    let routine: GoodNightRoutine

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(GoodNightRoutine.Step.allCases) { step in
                let state = routine.state(of: step)
                HStack(spacing: 14) {
                    Image(systemName: symbol(state))
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(tint(state))
                        .frame(width: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.label)
                            .font(TotemFont.tileName)
                            .foregroundStyle(theme.colors.text)
                        if let detail = detail(state) {
                            Text(detail)
                                .font(TotemFont.status)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                    }
                }
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func symbol(_ state: GoodNightRoutine.StepState) -> String {
        switch state {
        case .pending: "circle"
        case .done: "checkmark.circle.fill"
        case .skipped: "minus.circle"
        case .failed: "exclamationmark.circle.fill"
        }
    }

    private func tint(_ state: GoodNightRoutine.StepState) -> Color {
        switch state {
        case .pending, .skipped: theme.colors.textMuted
        case .done: theme.colors.positive
        case .failed: theme.colors.warning
        }
    }

    private func detail(_ state: GoodNightRoutine.StepState) -> String? {
        switch state {
        case .pending: nil
        case .done(let text), .skipped(let text), .failed(let text): text
        }
    }
}

/// Résumé du lendemain : météo, agenda, bac à sortir.
struct NightSummaryCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let summary: NightSummary?

    var body: some View {
        let format = FrenchFormat(time: services.environment.time)
        let now = services.environment.clock.now
        Card {
            VStack(alignment: .leading, spacing: 18) {
                if let summary {
                    SectionTitle(title: "\(format.relativeDay(summary.day, now: now)), \(format.dayMonth(summary.day))") {
                        DemoBadgeIfNeeded(mode: services.calendar.mode)
                    }
                    forecast(summary.forecast, format: format)
                    bins(summary.bins)
                    events(summary.events, format: format)
                } else {
                    SectionTitle("Demain")
                    Skeleton(height: 120)
                }
            }
        }
    }

    @ViewBuilder
    private func forecast(_ day: DayForecast?, format: FrenchFormat) -> some View {
        if let day {
            HStack(spacing: 14) {
                Image(systemName: WeatherCode.symbol(day.weatherCode, isDay: true))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 34))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(format.temperature(day.minC)) à \(format.temperature(day.maxC))")
                        .font(TotemFont.pillValue)
                        .foregroundStyle(theme.colors.text)
                    Text(weatherDetail(day))
                        .font(TotemFont.status)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text("Météo indisponible.")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
        }
    }

    private func weatherDetail(_ day: DayForecast) -> String {
        guard let rain = day.precipitationProbabilityMax, rain >= 30 else { return WeatherCode.label(day.weatherCode) }
        return "\(WeatherCode.label(day.weatherCode)), pluie \(rain)\u{00A0}%"
    }

    @ViewBuilder
    private func bins(_ bins: [BinRule]) -> some View {
        ForEach(bins) { bin in
            HStack(spacing: 12) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Color(hexString: bin.colorHex) ?? theme.colors.warning)
                    .accessibilityHidden(true)
                Text("Sortir le \(bin.label.lowercased()) ce soir")
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(theme.colors.text)
            }
        }
    }

    @ViewBuilder
    private func events(_ events: [CalendarEvent], format: FrenchFormat) -> some View {
        if events.isEmpty {
            Text("Rien à l'agenda.")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
        }
        ForEach(events) { event in
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(hexString: event.colorHex) ?? theme.colors.accent)
                    .frame(width: 4, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title)
                        .font(TotemFont.eventTitle)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(1)
                    Text(format.eventTime(start: event.start, isAllDay: event.isAllDay))
                        .font(TotemFont.status.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}
