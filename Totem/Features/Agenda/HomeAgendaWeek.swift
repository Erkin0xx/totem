import SwiftUI

/// Agenda de l'accueil au format Semaine (décision 029) : sept colonnes, d'aujourd'hui à dans six jours. Chaque
/// jour : nom court et numéro, ciel avec maximum et minimum, statut (télétravail, RTT, congé, férié, pont), deux ou
/// trois rendez-vous puis « N de plus », et des points discrets pour les anniversaires et les bacs. Aujourd'hui est
/// mis en avant, le week-end atténué. Un toucher sur un jour ouvre son détail (`DayStatusSheet`).
struct HomeAgendaWeek: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var data = WeekData()
    @State private var focus: AgendaDay?
    @State private var revision = 0
    /// Hauteur de la zone des rendez-vous, la même pour les sept colonnes.

    static let columnSpacing: CGFloat = 8

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let time = services.environment.time
            let calendar = services.calendar
            let days = AgendaWeekRules.days(
                now: timeline.date, events: data.events, statuses: data.statuses, holidays: data.holidays,
                birthdays: services.contacts.upcomingBirthdays, bins: services.settings.value.bins,
                forecasts: services.weather.snapshot?.daily ?? [], time: time
            )
            Card(padding: theme.space.cardPaddingCompact) {
                switch calendar.authorization {
                case .fullAccess:
                    HStack(alignment: .top, spacing: Self.columnSpacing) {
                        ForEach(days) { day in
                            Button { focus = day } label: {
                                DayColumn(day: day, now: timeline.date)
                            }
                            .buttonStyle(DayColumnStyle(isToday: day.isToday))
                        }
                    }
                    .frame(maxHeight: .infinity)
                case .notDetermined:
                    ErrorNote(message: "L'agenda n'est pas encore relié.") {
                        Task { await services.calendar.requestAccess() }
                    }
                default:
                    Text("Accès à l'agenda refusé : à autoriser dans Réglages de l'iPad, Totem, Calendriers.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                DemoBadgeIfNeeded(mode: calendar.mode)
                    .padding(theme.space.cardPaddingCompact + 8)
                    .allowsHitTesting(false)
            }
            .task(id: WeekKey(day: time.startOfDay(timeline.date), calendarRevision: calendar.revision,
                              events: calendar.events, authorized: calendar.authorization == .fullAccess,
                              revision: revision)) {
                data = await WeekData.load(from: services, now: timeline.date)
            }
        }
        .sheet(item: $focus, onDismiss: { revision += 1 }) { day in
            DayStatusSheet(focus: day)
        }
        .onHomeReturnOrCover { focus = nil }
    }
}

/// Relecture des sept jours : nouveau jour, relecture du magasin (tout changement d'un calendrier), événements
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
        .padding(.horizontal, 8)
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
    private var dots: some View {
        HStack(spacing: 6) {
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
        .frame(height: 14, alignment: .leading)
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
                Text(event.title)
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(titleLines)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
