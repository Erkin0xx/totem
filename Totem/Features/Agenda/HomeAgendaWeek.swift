import SwiftUI

/// Agenda de l'accueil au format Semaine (décision 029, révision « Agenda 5 jours + Musique ») : cinq colonnes
/// visibles, aujourd'hui en premier, et la bande défile jusqu'à quatorze jours (`AgendaWeekRules`). Chaque jour : nom
/// court et numéro, ciel avec maximum et minimum, statut (télétravail, RTT, congé, férié, pont), autant de
/// rendez-vous que la colonne en tient puis « N de plus », et des pictos discrets pour les anniversaires et les bacs.
/// Aujourd'hui est mis en avant, le week-end atténué. Un toucher sur un jour ouvre son détail (`DayStatusSheet`).
///
/// Le défilement est aimanté au jour et sans indicateur. Il ne change pas de page : la bande, défilement horizontal
/// imbriqué dans celui des pages, garde le geste commencé sur elle, même en butée. La bande revient sur aujourd'hui
/// après une minute sans toucher, au changement de jour et au retour automatique à l'accueil. Pendant qu'elle
/// défile, le verre de la carte passe en aplat, comme les pages en mouvement : sur l'A10, des colonnes qui glissent
/// sur un flou le feraient recalculer à chaque image.
struct HomeAgendaWeek: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var data = WeekData()
    @State private var focus: AgendaDay?
    @State private var revision = 0
    /// Premier jour visible, lié au défilement ; nil tant que la bande n'a pas bougé (aujourd'hui).
    @State private var leading: Date?
    /// Dernier déplacement de la bande, quelle qu'en soit la cause (doigt, action VoiceOver, défilement à trois
    /// doigts) : ces deux derniers ne passent pas par un toucher et ne comptent pas dans l'activité du routeur.
    @State private var lastBandMove = Date.distantPast
    @State private var motion = PagerMotion()

    /// Entre deux colonnes. 6 pt, et 6 pt de marge dans la colonne : à cinq colonnes à côté de la musique, le texte
    /// garde la largeur qu'il avait à sept colonnes sur toute la rangée (environ 114 pt).
    static let columnSpacing: CGFloat = 6
    /// Fréquence à laquelle la bande vérifie, quand elle a quitté aujourd'hui, s'il est temps d'y revenir.
    private static let returnPoll: Duration = .seconds(5)

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let time = services.environment.time
            let calendar = services.calendar
            let today = time.startOfDay(timeline.date)
            let days = AgendaWeekRules.days(
                now: timeline.date, events: data.events, statuses: data.statuses, holidays: data.holidays,
                birthdays: services.contacts.birthdays(withinDays: AgendaWeekRules.dayCount),
                bins: services.settings.value.bins,
                forecasts: services.weather.snapshot?.daily ?? [], time: time
            )
            let padding = theme.space.cardPaddingCompact
            Card(padding: 0) {
                switch calendar.authorization {
                case .fullAccess:
                    strip(days: days, today: today, now: timeline.date, isDemo: calendar.mode == .demo)
                        .padding(.vertical, padding)
                case .notDetermined:
                    ErrorNote(message: "L'agenda n'est pas encore relié.") {
                        Task { await services.calendar.requestAccess() }
                    }
                    .padding(padding)
                default:
                    Text("Accès à l'agenda refusé : à autoriser dans Réglages de l'iPad, Totem, Calendriers.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .padding(padding)
                }
            }
            .transformEnvironment(\.flattensGlass) { if motion.isMoving { $0 = true } }
            .task(id: WeekKey(day: today, calendarRevision: calendar.revision,
                              events: calendar.events, authorized: calendar.authorization == .fullAccess,
                              revision: revision)) {
                data = await WeekData.load(from: services, now: timeline.date)
            }
            .onChange(of: today) { _, today in show(today, animated: false) }
            .onChange(of: leading) { lastBandMove = services.environment.clock.now }
            .task(id: ReturnWatch(today: today, isAway: leading.map { $0 != today } ?? false)) {
                guard let leading, leading != today else { return }
                await watchReturn(today: today)
            }
        }
        .sheet(item: $focus, onDismiss: { revision += 1 }) { day in
            DayStatusSheet(focus: day)
        }
        .onHomeReturnOrCover {
            focus = nil
            show(services.environment.time.startOfDay(services.environment.clock.now), animated: false)
        }
    }

    private func strip(days: [AgendaDay], today: Date, now: Date, isDemo: Bool) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Self.columnSpacing) {
                ForEach(days) { day in
                    Button { focus = day } label: {
                        DayColumn(day: day, now: now, showsDemoBadge: isDemo && day.isToday)
                    }
                    .buttonStyle(DayColumnStyle(isToday: day.isToday))
                    .containerRelativeFrame(.horizontal, count: AgendaWeekRules.visibleDayCount,
                                            spacing: Self.columnSpacing)
                    .accessibilityAction(named: "Jours suivants") { turn(pages: 1, today: today) }
                    .accessibilityAction(named: "Jours précédents") { turn(pages: -1, today: today) }
                    .accessibilityAction(named: "Revenir à aujourd'hui") { show(today, animated: true) }
                }
            }
            .scrollTargetLayout()
            .background(PagerSwipeLock())
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .scrollView).minX
            } action: { _ in
                motion.noteMovement()
            }
        }
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollPosition(id: $leading)
        .scrollIndicators(.hidden)
        // Coupée au bord du contenu de la carte, pas au bord de la carte : avec des marges de défilement, le début
        // de la sixième colonne paraissait dans la marge de droite au repos.
        .padding(.horizontal, theme.space.cardPaddingCompact)
        .frame(maxHeight: .infinity)
    }

    /// Amène `day` en tête de la bande.
    private func show(_ day: Date, animated: Bool) {
        guard leading != nil, leading != day else { return }
        if animated, !reduceMotion {
            withAnimation(.smooth(duration: PageMotion.duration)) { leading = day }
        } else {
            leading = day
        }
    }

    /// Actions VoiceOver : cinq jours plus loin ou plus près, bornés à la bande.
    private func turn(pages: Int, today: Date) {
        let target = AgendaWeekRules.leadingDay(from: leading ?? today, pages: pages, today: today,
                                                time: services.environment.time)
        if reduceMotion {
            leading = target
        } else {
            withAnimation(.smooth(duration: PageMotion.duration)) { leading = target }
        }
    }

    /// Tant que la bande a quitté aujourd'hui, regarde toutes les cinq secondes s'il est temps d'y revenir : une
    /// minute après le dernier toucher dans la fenêtre ou le dernier déplacement de la bande.
    private func watchReturn(today: Date) async {
        let clock = services.environment.clock
        let router = services.router
        while !Task.isCancelled {
            if AgendaWeekRules.returnsToToday(leading: leading, today: today, lastActivity: router.lastActivity,
                                              lastBandMove: lastBandMove, now: clock.now) {
                show(today, animated: true)
                return
            }
            do {
                try await clock.sleep(for: Self.returnPoll)
            } catch {
                return
            }
        }
    }
}

/// Surveillance du retour sur aujourd'hui : relancée au changement de jour, et seulement quand la bande l'a quitté.
private struct ReturnWatch: Hashable {
    var today: Date
    var isAway: Bool
}

/// Relecture des jours de la bande : nouveau jour, relecture du magasin (tout changement d'un calendrier), événements
/// d'aujourd'hui et de demain modifiés, statut posé depuis la feuille.
private struct WeekKey: Hashable {
    var day: Date
    var calendarRevision: Int
    var events: [CalendarEvent]
    var authorized: Bool
    var revision: Int
}

/// Ce que la bande lit aux services, une fois par jour ou quand l'agenda change.
private struct WeekData {
    var events: [CalendarEvent] = []
    var statuses: [DayStatus] = []
    var holidays: [Holiday] = []

    @MainActor
    static func load(from services: AppServices, now: Date) async -> WeekData {
        let time = services.environment.time
        let start = time.startOfDay(now)
        let week = DateInterval(start: start, end: time.startOfDay(start, offsetDays: AgendaWeekRules.dayCount))
        var data = WeekData()
        guard services.calendar.authorization == .fullAccess else { return data }
        data.events = await services.calendar.events(in: week)
        data.statuses = await services.calendar.dayStatuses(in: week)
        // La veille et le lendemain de la semaine comptent pour les ponts, même à cheval sur deux années.
        let years = Set([-1, AgendaWeekRules.dayCount].map {
            time.calendar.component(.year, from: time.startOfDay(start, offsetDays: $0))
        })
        for year in years.sorted() { data.holidays += await services.holidays.holidays(year: year) }
        return data
    }
}

/// Fond de la colonne : aplat clair pour aujourd'hui, rien pour les autres ; un appui l'éclaircit.
private struct DayColumnStyle: ButtonStyle {
    let isToday: Bool

    func makeBody(configuration: Configuration) -> some View {
        ColumnBody(configuration: configuration, isToday: isToday)
    }

    private struct ColumnBody: View {
        @Environment(\.theme) private var theme
        let configuration: Configuration
        let isToday: Bool

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: theme.shape.controlRadius, style: .continuous)
            configuration.label
                .background {
                    if configuration.isPressed {
                        shape.fill(theme.materials.controlPressed)
                    } else if isToday {
                        shape.fill(theme.materials.control)
                    }
                }
                .contentShape(shape)
        }
    }
}

private struct DayColumn: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let day: AgendaDay
    let now: Date
    /// Badge « Démo » en bas de la colonne d'aujourd'hui, dans son fond clair : posé en bas à droite de la carte, il
    /// flottait seul sous une colonne souvent vide.
    let showsDemoBadge: Bool
    /// Hauteur laissée aux rendez-vous, propre à chaque colonne : un statut ou un férié en prend une part.
    @State private var eventsHeight: CGFloat = 0

    var body: some View {
        let format = FrenchFormat(time: services.environment.time)
        let titleLines = AgendaWeekRules.titleLines(height: eventsHeight)
        VStack(alignment: .leading, spacing: 8) {
            header
            weather(format: format)
            tag
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { eventsHeight = $0 }
                .overlay(alignment: .topLeading) {
                    WeekEventsLayout(count: day.events.count) {
                        ForEach(day.events) { event in
                            WeekEventLine(event: event, format: format, day: day.date, titleLines: titleLines)
                        }
                        ForEach(Array(day.events.indices), id: \.self) { index in
                            Text(HomeHeaderRules.foldedText(index + 1))
                                .font(TotemFont.caption.monospacedDigit())
                                .foregroundStyle(theme.colors.textMuted)
                                .lineLimit(1)
                        }
                    }
                    .clipped()
                }
            dots
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 10)
        .opacity(day.isWeekend && !day.isToday ? 0.6 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(format: format))
        .accessibilityHint("Ouvre le détail du jour")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(day.weekday.shortName)
                .font(TotemFont.bodyStrong)
                .foregroundStyle(day.isToday ? theme.colors.text : theme.colors.textMuted)
            Text("\(day.dayNumber)")
                .font(TotemFont.title.monospacedDigit())
                .foregroundStyle(theme.colors.text)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(height: 28, alignment: .leading)
    }

    @ViewBuilder
    private func weather(format: FrenchFormat) -> some View {
        HStack(spacing: 6) {
            if let forecast = day.forecast {
                Image(systemName: WeatherCode.symbol(forecast.weatherCode, isDay: true))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 26)
                Text(format.temperature(forecast.maxC))
                    .foregroundStyle(theme.colors.text)
                Text(format.temperature(forecast.minC))
                    .foregroundStyle(theme.colors.textMuted)
            }
        }
        .font(TotemFont.caption.monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(height: 24, alignment: .leading)
    }

    private var tag: some View {
        Group {
            if let tag = day.tag {
                Text(tag.label)
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(theme.materials.control, in: Capsule())
            }
        }
        .frame(height: 24, alignment: .leading)
    }

    /// Un cadeau par anniversaire, une poubelle les jours de ramassage : discrets et neutres, en bas de la colonne
    /// (le vert du bac ne doit pas se confondre avec le vert des états).
    @ViewBuilder
    private var dots: some View {
        if showsDemoBadge {
            // Badge à côté des pictos s'ils tiennent ensemble, sinon au-dessus (colonne étroite, la nuit).
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 6) {
                    pictos
                    Spacer(minLength: 6)
                    DemoBadge()
                }
                VStack(alignment: .leading, spacing: 4) {
                    DemoBadge()
                    HStack(spacing: 6) { pictos }
                        .frame(height: 14, alignment: .leading)
                }
            }
        } else {
            HStack(spacing: 6) { pictos }
                .frame(height: 14, alignment: .leading)
        }
    }

    @ViewBuilder
    private var pictos: some View {
        ForEach(day.birthdays) { _ in
            Image(systemName: "gift.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.colors.textMuted)
        }
        if !day.bins.isEmpty {
            Image(systemName: "trash.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.colors.textMuted)
        }
    }

    private func spoken(format: FrenchFormat) -> String {
        var parts = [format.longDate(day.date)]
        if day.isToday { parts.append("aujourd'hui") }
        if let forecast = day.forecast {
            parts.append("\(WeatherCode.label(forecast.weatherCode).lowercased()), maximum \(format.temperature(forecast.maxC)), minimum \(format.temperature(forecast.minC))")
        }
        if let tag = day.tag { parts.append(tag.spoken) }
        if day.events.isEmpty {
            parts.append("rien de prévu")
        } else {
            parts += day.events.map { event in
                event.isAllDay ? "\(event.title), toute la journée" : "\(event.title) à \(format.spokenClock(event.start))"
            }
        }
        parts += day.birthdays.map { "anniversaire de \($0.name)" }
        parts += day.bins.map { "\($0.label.lowercased()) ramassé" }
        return parts.joined(separator: ", ")
    }
}

/// Rendez-vous d'une colonne, chacun à sa hauteur réelle à la largeur de la colonne, puis la ligne « N de plus »
/// s'ils ne tiennent pas tous (`AgendaWeekRules.fitEvents`). Les `count` premières vues sont les rendez-vous, les
/// `count` suivantes les lignes « 1 de plus » à « count de plus » : le gabarit pose celle qui convient et met le
/// reste sous la colonne, que `clipped()` cache.
private struct WeekEventsLayout: Layout {
    let count: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = ProposedViewSize(width: bounds.width, height: nil)
        let events = Array(subviews.prefix(count))
        let labels = Array(subviews.dropFirst(count))
        let heights = events.map { $0.sizeThatFits(width).height }
        let moreHeight = labels.first?.sizeThatFits(width).height ?? 0
        let fit = AgendaWeekRules.fitEvents(heights: heights, moreHeight: moreHeight, available: bounds.height)
        var y = bounds.minY
        let hidden = CGPoint(x: bounds.minX, y: bounds.maxY + 1_000)
        for (index, event) in events.enumerated() {
            let shown = index < fit.shown
            event.place(at: shown ? CGPoint(x: bounds.minX, y: y) : hidden, anchor: .topLeading,
                        proposal: ProposedViewSize(width: bounds.width, height: heights[index]))
            if shown { y += heights[index] + AgendaWeekRules.lineSpacing }
        }
        for (index, label) in labels.enumerated() {
            let shown = index + 1 == fit.more
            label.place(at: shown ? CGPoint(x: bounds.minX, y: y) : hidden, anchor: .topLeading, proposal: width)
        }
    }
}

/// Un rendez-vous dans une colonne : rail neutre, point de la couleur du calendrier devant l'heure, titre dessous.
private struct WeekEventLine: View {
    @Environment(\.theme) private var theme
    let event: CalendarEvent
    let format: FrenchFormat
    let day: Date
    let titleLines: Int

    private var timeText: String {
        switch AgendaWeekRules.eventTime(event, on: day, time: format.time) {
        case .allDay: "Journée"
        case .start(let start): format.clock(start)
        case .until(let end): "Jusqu'à \(format.clock(end))"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Capsule()
                .fill(theme.colors.textTertiary)
                .frame(width: 3)
                .padding(.vertical, 3)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color(hexString: event.colorHex) ?? theme.colors.textMuted)
                        .frame(width: 6, height: 6)
                    Text(timeText)
                        .font(TotemFont.caption.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                }
                // Rétréci plutôt que coupé au milieu d'un mot quand la colonne est étroite (la nuit, la bande cède
                // de la largeur à la musique alignée sur la rangée 1).
                Text(event.title)
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(titleLines)
                    .minimumScaleFactor(0.85)
                    .allowsTightening(true)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
