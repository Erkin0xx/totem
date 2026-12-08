import SwiftUI

/// Agenda du jour et du lendemain matin ; le calendrier de sa copine dans sa couleur. Accès aux statuts du jour.
struct HomeAgendaCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var showsStatuses = false
    @State private var todayStatus: DayStatus?
    @State private var statusRevision = 0

    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = services.calendar
            let time = services.environment.time
            let format = FrenchFormat(time: time)
            let groups = AgendaRules.split(calendar.events, now: context.date, time: time)
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    header(calendar: calendar)
                    switch calendar.authorization {
                    case .fullAccess:
                        if groups.today.isEmpty && groups.tomorrow.isEmpty {
                            Text("Rien de prévu d'ici demain midi.")
                                .font(TotemFont.body)
                                .foregroundStyle(theme.colors.textMuted)
                        } else {
                            ScrollView(.vertical) {
                                LazyVStack(alignment: .leading, spacing: 8) {
                                    group("Aujourd'hui", groups.today, now: context.date, format: format)
                                    group("Demain matin", groups.tomorrow, now: context.date, format: format)
                                }
                            }
                            .scrollIndicators(.hidden)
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
            }
            .task(id: TodayKey(day: time.startOfDay(context.date), count: calendar.events.count, revision: statusRevision)) {
                let today = time.dayInterval(containing: context.date)
                todayStatus = await services.calendar.dayStatuses(in: today).first
            }
        }
        .sheet(isPresented: $showsStatuses, onDismiss: { statusRevision += 1 }) {
            DayStatusSheet()
        }
        .onHomeReturn { showsStatuses = false }
    }

    private func header(calendar: any CalendarService) -> some View {
        HStack(spacing: 10) {
            Text("Agenda")
                .font(TotemFont.sectionTitle)
                .tracking(-0.5)
                .foregroundStyle(theme.colors.text)
                .accessibilityAddTraits(.isHeader)
            DemoBadgeIfNeeded(mode: calendar.mode)
            Spacer(minLength: 8)
            if let todayStatus {
                Text(todayStatus.kind.title)
                    .font(TotemFont.captionBold)
                    .foregroundStyle(theme.colors.primaryText)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(theme.colors.positive, in: Capsule())
                    .accessibilityLabel("Statut du jour : \(todayStatus.kind.title)")
            }
            Button {
                showsStatuses = true
            } label: {
                Label("Statut du jour", systemImage: "calendar.badge.plus")
                    .font(TotemFont.bodyBold)
            }
            .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
            .disabled(calendar.authorization != .fullAccess)
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ events: [CalendarEvent], now: Date, format: FrenchFormat) -> some View {
        if !events.isEmpty {
            CardLabel(title)
                .padding(.top, 2)
            ForEach(events) { event in
                EventRow(event: event, now: now, format: format)
            }
        }
    }
}

private struct TodayKey: Hashable {
    var day: Date
    var count: Int
    var revision: Int
}

private struct EventRow: View {
    @Environment(\.theme) private var theme
    let event: CalendarEvent
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let tint = Color(hexString: event.colorHex) ?? theme.colors.accent
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(tint)
                .frame(width: 4, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(TotemFont.eventTitle)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                Text(detail)
                    .font(TotemFont.status)
                    .monospacedDigit()
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if event.isPartner, let name = event.calendarTitle {
                Text(name)
                    .font(TotemFont.captionBold)
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .overlay(Capsule().strokeBorder(tint.opacity(0.6), lineWidth: 1))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts: [String] = []
        if event.isAllDay {
            parts.append("Journée")
        } else if event.start <= now && now < event.end {
            parts.append("En ce moment, jusqu'à \(format.clock(event.end))")
        } else {
            parts.append(event.start == event.end ? format.clock(event.start)
                         : "\(format.clock(event.start)) à \(format.clock(event.end))")
        }
        if let location = event.location { parts.append(location) }
        return parts.joined(separator: " · ")
    }
}
