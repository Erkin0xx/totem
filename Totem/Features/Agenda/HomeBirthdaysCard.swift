import SwiftUI

/// Les 3 prochains anniversaires, côte à côte pour tenir dans la colonne droite ;
/// « Aujourd'hui » et « Demain » en évidence.
struct HomeBirthdaysCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { context in
            let contacts = services.contacts
            let format = FrenchFormat(time: services.environment.time)
            let birthdays = contacts.upcomingBirthdays.prefix(3)
            Card(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        CardLabel("Anniversaires")
                        Spacer()
                        DemoBadgeIfNeeded(mode: contacts.mode)
                    }
                    if case .notConfigured = contacts.health {
                        ErrorNote(message: "Contacts non reliés.") {
                            Task { await services.contacts.requestAccess() }
                        }
                    } else if birthdays.isEmpty {
                        Text(contacts.health.message ?? "Aucun anniversaire à venir.")
                            .font(TotemFont.status)
                            .foregroundStyle(theme.colors.textMuted)
                            .lineLimit(2)
                    } else {
                        HStack(alignment: .top, spacing: 8) {
                            ForEach(Array(birthdays)) { birthday in
                                cell(birthday, now: context.date, format: format)
                            }
                        }
                    }
                }
            }
        }
    }

    private func cell(_ birthday: Birthday, now: Date, format: FrenchFormat) -> some View {
        let days = format.time.daysBetween(now, birthday.date)
        let isSoon = days <= 1
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if days == 0 {
                    Image(systemName: "gift.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.colors.warning)
                }
                Text(birthday.name)
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Text(isSoon ? format.relativeDay(birthday.date, now: now) : format.dayMonth(birthday.date))
                .font(isSoon ? TotemFont.captionBold : TotemFont.status)
                .foregroundStyle(isSoon ? theme.colors.primaryText : theme.colors.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, isSoon ? 8 : 0)
                .frame(height: 24)
                .background(isSoon ? theme.colors.warning : Color.clear, in: Capsule())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Anniversaire de \(birthday.name), \(format.relativeDay(birthday.date, now: now))\(birthday.age.map { ", \($0) ans" } ?? "")")
    }
}
