import SwiftUI

/// Provisoire (socle) : les 3 prochains anniversaires. Le lot Météo et agenda la remplace.
struct HomeBirthdaysCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let format = FrenchFormat(time: services.environment.time)
        let now = services.environment.clock.now
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                CardLabel("Anniversaires")
                ForEach(services.contacts.upcomingBirthdays.prefix(3)) { birthday in
                    HStack {
                        Text(birthday.name)
                            .font(TotemFont.bodyBold)
                            .foregroundStyle(theme.colors.text)
                        Spacer()
                        Text(format.relativeDay(birthday.date, now: now, short: true))
                            .font(TotemFont.status)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                }
            }
        }
    }
}
