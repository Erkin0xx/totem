import SwiftUI

/// Bacs à sortir, la veille de la collecte à partir de l'heure réglée (demi-carte) : les bacs dans leur couleur,
/// un anneau d'alerte si la collecte est ce matin, et un bouton rond pour dire que c'est fait. Pas de texte :
/// VoiceOver lit « Bac jaune à sortir, collecte demain ».
struct HomeBinCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.allowedTones) private var allowedTones

    static let binDiameter: CGFloat = 44

    var body: some View {
        TimelineView(.everyMinute) { context in
            let time = services.environment.time
            if let reminder = BinRules.reminder(services.settings.value.bins, now: context.date, time: time) {
                Card(padding: theme.space.cardPaddingCompact, alignment: .leading) {
                    HStack(spacing: theme.space.grid) {
                        HStack(spacing: -8) {
                            ForEach(reminder.rules.prefix(3)) { rule in
                                bin(rule, urgent: reminder.isCollectionToday)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(spoken(reminder))
                        Spacer(minLength: theme.space.grid)
                        RoundIconButton(systemImage: "checkmark", label: "\(reminder.title) sorti", kind: .primary,
                                        diameter: 60) {
                            let bins = services.settings.value.bins
                            services.settings.value.bins.doneCollectionDays =
                                BinRules.markingDone(reminder.collectionDay, in: bins, now: context.date, time: time)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }
    }

    private func bin(_ rule: BinRule, urgent: Bool) -> some View {
        Image(systemName: "trash.fill")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(theme.ink(for: rule.colorHex))
            .frame(width: Self.binDiameter, height: Self.binDiameter)
            .background(Color(hexString: rule.colorHex) ?? theme.colors.textMuted, in: Circle())
            .overlay {
                if urgent {
                    Circle()
                        .strokeBorder(theme.colors.color(HomeTones.bins(isCollectionToday: true), allowed: allowedTones,
                                                         neutral: theme.colors.text), lineWidth: 2)
                        .padding(-4)
                }
            }
            .padding(urgent ? 4 : 0)
    }

    private func spoken(_ reminder: BinReminder) -> String {
        "\(reminder.title) à sortir, collecte \(reminder.isCollectionToday ? "ce matin" : "demain")"
    }
}
