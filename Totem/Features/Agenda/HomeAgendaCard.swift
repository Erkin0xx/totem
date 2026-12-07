import SwiftUI

/// Provisoire (socle) : agenda du jour et du lendemain matin. Le lot Météo et agenda la remplace.
struct HomeAgendaCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let calendar = services.calendar
        let format = FrenchFormat(time: services.environment.time)
        let now = services.environment.clock.now
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Agenda") { DemoBadgeIfNeeded(mode: calendar.mode) }
                if calendar.events.isEmpty {
                    Text("Rien de prévu d'ici demain midi.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                }
                ForEach(calendar.events.prefix(4)) { event in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(hexString: event.colorHex) ?? theme.colors.accent)
                            .frame(width: 4, height: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.title)
                                .font(TotemFont.eventTitle)
                                .foregroundStyle(theme.colors.text)
                            Text(format.eventWhen(start: event.start, end: event.end, isAllDay: event.isAllDay, now: now))
                                .font(TotemFont.status)
                                .monospacedDigit()
                                .foregroundStyle(theme.colors.textMuted)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
