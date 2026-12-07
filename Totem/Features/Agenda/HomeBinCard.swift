import SwiftUI

/// Rappel du bac à sortir, la veille de la collecte à partir de l'heure réglée, avec un bouton « Fait ».
struct HomeBinCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { context in
            let time = services.environment.time
            if let reminder = BinRules.reminder(services.settings.value.bins, now: context.date, time: time) {
                Card(padding: 12) {
                    HStack(spacing: 12) {
                        HStack(spacing: -8) {
                            ForEach(reminder.rules) { rule in
                                Image(systemName: "trash.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(theme.ink(for: rule.colorHex))
                                    .frame(width: 36, height: 36)
                                    .background(Color(hexString: rule.colorHex) ?? theme.colors.positive, in: Circle())
                            }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reminder.title)
                                .font(TotemFont.tileName)
                                .foregroundStyle(theme.colors.text)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Text(reminder.isCollectionToday ? "Collecte ce matin" : "Collecte demain")
                                .font(TotemFont.status)
                                .lineLimit(1)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                        Spacer(minLength: 8)
                        Button("Fait") {
                            let bins = services.settings.value.bins
                            services.settings.value.bins.doneCollectionDays =
                                BinRules.markingDone(reminder.collectionDay, in: bins, now: context.date, time: time)
                        }
                        .buttonStyle(PrimaryButtonStyle(minHeight: theme.space.minTouch))
                        .accessibilityLabel("\(reminder.title) sorti")
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }
    }
}
