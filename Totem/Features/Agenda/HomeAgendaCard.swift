import SwiftUI

/// Agenda du jour et du lendemain matin ; le calendrier de sa copine dans sa couleur. Accès aux statuts du jour.
/// Seulement des lignes entières : ce qui ne tient pas est compté par « +N » dans l'en-tête (`AgendaFit`).
struct HomeAgendaCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.cardFillsHeight) private var fillsHeight
    @State private var showsStatuses = false
    @State private var todayStatus: DayStatus?
    @State private var statusRevision = 0
    /// Hauteur de la zone de liste, mesurée : la liste en prend toute la hauteur.
    @State private var listHeight: CGFloat = 0

    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = services.calendar
            let time = services.environment.time
            let format = FrenchFormat(time: time)
            let groups = AgendaRules.split(calendar.events, now: context.date, time: time)
            let lines = calendar.authorization == .fullAccess
                ? AgendaLine.lines(today: AgendaRules.homeOrder(groups.today, now: context.date),
                                   tomorrow: AgendaRules.homeOrder(groups.tomorrow, now: context.date))
                : []
            let fit = AgendaFit.fit(lines.map(\.fit), available: fillsHeight ? listHeight : .infinity,
                                    spacing: AgendaLine.spacing, maxEvents: AgendaLine.maxEvents)
            Card {
                VStack(alignment: .leading, spacing: theme.space.grid) {
                    header(calendar: calendar, hiddenEvents: fit.hiddenEvents)
                    switch calendar.authorization {
                    case .fullAccess:
                        if lines.isEmpty {
                            Text("Rien de prévu")
                                .font(TotemFont.body)
                                .foregroundStyle(theme.colors.textMuted)
                        } else if fillsHeight {
                            Color.clear
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                                .overlay(alignment: .topLeading) {
                                    AgendaList(lines: lines, shown: fit.shownLines, now: context.date, format: format)
                                }
                        } else {
                            AgendaList(lines: lines, shown: fit.shownLines, now: context.date, format: format)
                        }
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
                .frame(maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
            }
            .task(id: TodayKey(day: time.startOfDay(context.date), count: calendar.events.count, revision: statusRevision)) {
                let today = time.dayInterval(containing: context.date)
                todayStatus = await services.calendar.dayStatuses(in: today).first
            }
        }
        .sheet(isPresented: $showsStatuses, onDismiss: { statusRevision += 1 }) {
            DayStatusSheet()
        }
        .onHomeReturnOrCover { showsStatuses = false }
    }

    private func header(calendar: any CalendarService, hiddenEvents: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "calendar")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.colors.textMuted)
                .accessibilityLabel("Agenda")
                .accessibilityAddTraits(.isHeader)
            DemoBadgeIfNeeded(mode: calendar.mode)
            Spacer(minLength: 8)
            if hiddenEvents > 0 {
                Text("+\(hiddenEvents)")
                    .font(TotemFont.caption.monospacedDigit())
                    .foregroundStyle(theme.colors.text)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(theme.materials.control, in: Capsule())
                    .accessibilityLabel(hiddenEvents == 1 ? "Un autre événement" : "\(hiddenEvents) autres événements")
            }
            // Statut posé : pastille neutre qui ouvre la feuille ; sinon un bouton rond.
            if let todayStatus {
                Button { showsStatuses = true } label: {
                    Text(todayStatus.kind.title)
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.text)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(theme.materials.control, in: Capsule())
                        .frame(minWidth: theme.space.minTouchFloor, minHeight: theme.space.minTouchFloor)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(calendar.authorization != .fullAccess)
                .accessibilityLabel("Statut du jour : \(todayStatus.kind.title)")
                .accessibilityHint("Ouvre les statuts du jour")
            } else {
                RoundIconButton(systemImage: "calendar.badge.plus", label: "Poser un statut du jour", kind: .secondary,
                                diameter: theme.space.minTouchFloor) {
                    showsStatuses = true
                }
                .disabled(calendar.authorization != .fullAccess)
            }
        }
        .frame(height: 44)
    }
}

private struct TodayKey: Hashable {
    var day: Date
    var count: Int
    var revision: Int
}

/// Ligne de l'agenda de l'accueil : un événement, ou le titre du groupe du lendemain.
private enum AgendaLine: Identifiable {
    case tomorrow
    case event(CalendarEvent)

    static let eventHeight: CGFloat = 32
    static let labelHeight: CGFloat = 20
    static let spacing: CGFloat = 4
    /// Au plus quatre événements sur une carte pleine (spécification, 4.2).
    static let maxEvents = 4

    var id: String {
        switch self {
        case .tomorrow: "demain"
        case .event(let event): event.id
        }
    }

    var fit: AgendaFit.Line {
        switch self {
        case .tomorrow: AgendaFit.Line(height: Self.labelHeight, isEvent: false)
        case .event: AgendaFit.Line(height: Self.eventHeight, isEvent: true)
        }
    }

    static func lines(today: [CalendarEvent], tomorrow: [CalendarEvent]) -> [AgendaLine] {
        today.map(AgendaLine.event) + (tomorrow.isEmpty ? [] : [.tomorrow] + tomorrow.map(AgendaLine.event))
    }
}

private struct AgendaList: View {
    @Environment(\.theme) private var theme
    let lines: [AgendaLine]
    let shown: Int
    let now: Date
    let format: FrenchFormat

    var body: some View {
        VStack(alignment: .leading, spacing: AgendaLine.spacing) {
            ForEach(lines.prefix(shown)) { line in
                switch line {
                case .tomorrow:
                    Text("Demain")
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                        .frame(height: AgendaLine.labelHeight, alignment: .bottomLeading)
                        .accessibilityAddTraits(.isHeader)
                case .event(let event):
                    EventRow(event: event, now: now, format: format)
                        .frame(height: AgendaLine.eventHeight)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// Barre de la couleur du calendrier, titre, heure de début ; en cours : point blanc et heure de fin.
private struct EventRow: View {
    @Environment(\.theme) private var theme
    let event: CalendarEvent
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let isOngoing = !event.isAllDay && event.start <= now && now < event.end
        HStack(spacing: theme.space.grid) {
            Capsule()
                .fill(Color(hexString: event.colorHex) ?? theme.colors.textMuted)
                .frame(width: 4, height: 24)
            Text(event.title)
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
            Spacer(minLength: theme.space.iconGap)
            if isOngoing {
                Circle()
                    .fill(theme.colors.text)
                    .frame(width: 8, height: 8)
            }
            Text(trailing(isOngoing: isOngoing))
                .font(TotemFont.body.monospacedDigit())
                .foregroundStyle(theme.colors.textMuted)
                .lineLimit(1)
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(isOngoing: isOngoing))
    }

    private func trailing(isOngoing: Bool) -> String {
        if event.isAllDay { return "Journée" }
        if isOngoing { return "→ \(format.clock(event.end))" }
        return format.clock(event.start)
    }

    private func spoken(isOngoing: Bool) -> String {
        let owner = event.isPartner ? event.calendarTitle.map { ", \($0)" } ?? "" : ""
        if event.isAllDay { return "\(event.title), toute la journée\(owner)" }
        if isOngoing { return "\(event.title), en cours jusqu'à \(format.clock(event.end))\(owner)" }
        return "\(event.title), à \(format.clock(event.start))\(owner)"
    }
}
