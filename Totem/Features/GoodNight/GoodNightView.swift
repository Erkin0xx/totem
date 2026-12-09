import SwiftUI

/// Bonne nuit (maquette U3) : titre et heure à gauche, étapes de la routine et lendemain dans un panneau
/// à droite, puis écran sombre. Le retour à l'accueil automatique ne le ferme pas (décision 020) ;
/// le bouton retour arrête le mode.
struct GoodNightView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        if let handler = GoodNightModeHandler.current(services) {
            content(handler)
        } else {
            FullScreenScaffold {
                BackPill(title: BackPill.back) { services.router.dismiss(.goodNight) }
            } content: {
                EmptyView()
            }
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
            let isAwake = routine.phase == .awake
            // En mode Invité, la fin de Bonne nuit rend l'écran Invité, pas l'accueil.
            let isGuest = services.modes.isActive(.guest)
            let destination = isGuest ? "l'écran Invité" : "l'accueil"
            FullScreenScaffold {
                BackPill(title: isGuest ? BackPill.back : "Accueil",
                         accessibilityLabel: isAwake ? "Terminer la nuit et revenir à \(destination)"
                                                     : "Arrêter Bonne nuit et revenir à \(destination)") {
                    Task {
                        do {
                            try await services.modes.deactivate(.goodNight)
                        } catch {
                            // La sortie de Bonne nuit ne lève pas d'erreur aujourd'hui ; on revient à l'accueil quand même.
                            Log.app.error("Bonne nuit non arrêtée : \(error.localizedDescription, privacy: .public)")
                        }
                        // La page seule : `show(.home)` fermerait aussi l'écran Invité que la désactivation vient de remettre.
                        services.router.page = .home
                    }
                }
            } content: {
                HStack(alignment: .top, spacing: 40) {
                    VStack(alignment: .leading, spacing: theme.space.section) {
                        GoodNightTitle(isAwake: isAwake)
                        Spacer(minLength: 0)
                        Button {
                            handler.goDark()
                        } label: {
                            Label("Écran sombre", systemImage: "moon.fill")
                                .frame(width: 228)
                        }
                        .buttonStyle(PrimaryButtonStyle(minHeight: theme.space.minTouch))
                    }
                    // Aligné sur la pastille de retour à gauche, et sur la première étape du panneau en haut.
                    .padding(.top, theme.space.cardPadding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                    Card {
                        VStack(alignment: .leading, spacing: theme.space.gutter) {
                            if !isAwake {
                                GoodNightSteps(routine: routine)
                            }
                            NightSummaryInset(summary: routine.summary)
                        }
                    }
                    .frame(width: 460)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if isAwake { handler.wakeBriefly() }
            }
        }
    }
}

/// « Bonne nuit » en grand et l'heure ; au réveil bref, la date et l'heure seules.
private struct GoodNightTitle: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let isAwake: Bool

    var body: some View {
        TimelineView(.everyMinute) { context in
            let format = FrenchFormat(time: services.environment.time)
            VStack(alignment: .leading, spacing: theme.space.iconGap) {
                if isAwake {
                    Text(format.longDate(context.date))
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                    Text(format.clock(context.date))
                        .font(TotemFont.display)
                        .tracking(theme.typography.displayTracking)
                        .foregroundStyle(theme.colors.text)
                        .accessibilityLabel("Il est \(format.clock(context.date))")
                } else {
                    Text("Bonne nuit")
                        .font(TotemFont.displayLight)
                        .tracking(theme.typography.displayTracking)
                        .foregroundStyle(theme.colors.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(format.clock(context.date))
                        .font(TotemFont.value)
                        .tracking(theme.typography.valueTracking)
                        .foregroundStyle(theme.colors.textMuted)
                        .accessibilityLabel("Il est \(format.clock(context.date))")
                }
            }
        }
    }
}

/// Étapes de la routine, numérotées : rond gris à faire, rond blanc fait.
private struct GoodNightSteps: View {
    @Environment(\.theme) private var theme
    let routine: GoodNightRoutine

    var body: some View {
        VStack(spacing: 0) {
            let steps = GoodNightRoutine.Step.allCases
            ForEach(Array(steps.enumerated()), id: \.element) { index, step in
                let state = routine.state(of: step)
                HStack(spacing: theme.space.gutter) {
                    StepBadge(number: index + 1, state: state)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(step.label)
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.text)
                        if let detail = GoodNightStepText.detail(state) {
                            Text(detail)
                                .font(TotemFont.caption)
                                .foregroundStyle(theme.colors.textMuted)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, theme.space.iconGap)
                .frame(minHeight: 56)
                .overlay(alignment: .bottom) {
                    if index < steps.count - 1 {
                        Rectangle().fill(theme.colors.separator).frame(height: 0.5)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(GoodNightStepText.spoken(step, number: index + 1, state: state))
            }
        }
    }
}

/// Pastille d'étape : rond de 32 à 10 % et chiffre blanc ; faite : rond blanc et chiffre noir ;
/// passée : rond pointillé et tiret gris ; en échec : point d'exclamation en alerte.
private struct StepBadge: View {
    @Environment(\.theme) private var theme
    let number: Int
    let state: GoodNightRoutine.StepState

    var body: some View {
        let isDone = if case .done = state { true } else { false }
        let isFailed = if case .failed = state { true } else { false }
        let isSkipped = if case .skipped = state { true } else { false }
        ZStack {
            if isSkipped {
                Circle().strokeBorder(theme.colors.textMuted, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            } else {
                Circle().fill(isDone ? theme.colors.primary : theme.materials.control)
            }
            if isFailed {
                Image(systemName: "exclamationmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.colors.warning)
            } else if isSkipped {
                Image(systemName: "minus")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
            } else {
                Text("\(number)")
                    .font(TotemFont.caption.monospacedDigit())
                    .foregroundStyle(isDone ? theme.colors.primaryText : theme.colors.text)
            }
        }
        .frame(width: 32, height: 32)
    }
}

/// Lendemain, dans un encart du panneau : météo, bacs à sortir, agenda.
struct NightSummaryInset: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let summary: NightSummary?

    var body: some View {
        let format = FrenchFormat(time: services.environment.time)
        let now = services.environment.clock.now
        let isGuest = services.modes.isActive(.guest)
        PanelInset {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                HStack(spacing: theme.space.iconGap) {
                    Text(summary.map { "\(format.relativeDay($0.day, now: now)), \(format.dayMonth($0.day))" } ?? "Demain")
                        .font(TotemFont.bodyStrong)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if !isGuest { DemoBadgeIfNeeded(mode: services.calendar.mode) }
                }
                if let summary {
                    HStack(spacing: theme.space.section) {
                        forecast(summary.forecast, format: format)
                        bins(summary.bins)
                    }
                    if let visible = GoodNightRules.visibleEvents(summary.events, isGuest: isGuest) {
                        events(visible, format: format)
                    }
                } else {
                    Skeleton(height: 96)
                }
            }
        }
    }

    @ViewBuilder
    private func forecast(_ day: DayForecast?, format: FrenchFormat) -> some View {
        if let day {
            HStack(spacing: theme.space.iconGap) {
                Image(systemName: WeatherCode.symbol(day.weatherCode, isDay: true))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 28))
                    .accessibilityHidden(true)
                Text(format.temperature(day.maxC))
                    .font(TotemFont.value)
                    .tracking(theme.typography.valueTracking)
                    .foregroundStyle(theme.colors.text)
                Text(format.temperature(day.minC))
                    .font(TotemFont.body.monospacedDigit())
                    .foregroundStyle(theme.colors.textMuted)
                if let rain = day.precipitationProbabilityMax, rain >= GoodNightStepText.rainThreshold {
                    Image(systemName: "umbrella.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.colors.text)
                        .padding(.leading, 4)
                }
            }
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(GoodNightStepText.spokenForecast(day, format: format))
        } else {
            Image(systemName: "cloud")
                .font(.system(size: 28))
                .foregroundStyle(theme.colors.textTertiary)
                .accessibilityLabel("Météo indisponible")
        }
    }

    @ViewBuilder
    private func bins(_ bins: [BinRule]) -> some View {
        if !bins.isEmpty {
            HStack(spacing: -8) {
                ForEach(bins.prefix(3)) { bin in
                    IconCircle(systemImage: "trash.fill", fill: Color(hexString: bin.colorHex) ?? theme.colors.surface3,
                               foreground: theme.ink(for: bin.colorHex), diameter: 44)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(bins.map { "\($0.label) à sortir ce soir" }.joined(separator: ", "))
        }
    }

    @ViewBuilder
    private func events(_ events: [CalendarEvent], format: FrenchFormat) -> some View {
        if events.isEmpty {
            Text("Rien à l'agenda")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
        } else {
            VStack(alignment: .leading, spacing: theme.space.iconGap) {
                ForEach(events) { event in
                    HStack(spacing: theme.space.grid) {
                        Capsule()
                            .fill(Color(hexString: event.colorHex) ?? theme.colors.textMuted)
                            .frame(width: 4, height: 22)
                        Text(format.eventTime(start: event.start, isAllDay: event.isAllDay))
                            .font(TotemFont.body.monospacedDigit())
                            .foregroundStyle(theme.colors.textMuted)
                            .fixedSize()
                        WordClippedText(text: event.title, font: TotemFont.body, size: 17, weight: .medium, lines: 1)
                            .foregroundStyle(theme.colors.text)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(format.eventTime(start: event.start, isAllDay: event.isAllDay)), \(event.title)")
                }
            }
        }
    }
}
