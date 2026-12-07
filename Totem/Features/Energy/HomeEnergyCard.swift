import SwiftUI

/// Consommation de la veille sur l'accueil : kWh, écart avec la semaine précédente. Ouvre le détail.
struct HomeEnergyCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let energy = services.energy
        let now = services.environment.clock.now
        let format = EnergyFormat(time: services.environment.time)
        Button {
            services.router.present(.energy)
        } label: {
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        CardLabel(title(energy.summary, now: now, format: format))
                        Spacer(minLength: 8)
                        DemoBadgeIfNeeded(mode: energy.mode)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.colors.textMuted)
                    }
                    if let summary = energy.summary {
                        values(summary, now: now, format: format)
                    } else {
                        placeholder(energy)
                    }
                }
                .frame(minHeight: 76, alignment: .topLeading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenSummary(energy, now: now, format: format))
        .accessibilityHint("Ouvre le détail de la consommation")
        .accessibilityAddTraits(.isButton)
    }

    private func title(_ summary: EnergySummary?, now: Date, format: EnergyFormat) -> String {
        guard let summary else { return "Électricité" }
        return "Électricité · \(format.dayLabel(summary.day.date, now: now))"
    }

    @ViewBuilder
    private func values(_ summary: EnergySummary, now: Date, format: EnergyFormat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(format.kWh(summary.day.totalKWh))
                .font(TotemFont.pillValue)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if !summary.day.isComplete {
                Text("partiel")
                    .font(TotemFont.captionBold)
                    .foregroundStyle(theme.colors.warning)
            }
            Spacer(minLength: 8)
            if let percent = summary.deltaPercent {
                EnergyDeltaBadge(percent: percent, isComparable: summary.isComparable, time: services.environment.time)
            }
        }
        Text(detailLine(summary, now: now, format: format))
            .font(TotemFont.caption)
            .foregroundStyle(isYesterday(summary, now: now) ? theme.colors.textMuted : theme.colors.warning)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    private func detailLine(_ summary: EnergySummary, now: Date, format: EnergyFormat) -> String {
        guard isYesterday(summary, now: now) else { return "Veille pas encore publiée" }
        let cost = "≈ \(format.euros(summary.cost))"
        guard let reference = summary.reference, let delta = summary.deltaKWh else {
            return "\(cost) · pas de comparaison"
        }
        return "\(format.signedKWh(delta)) vs \(format.referenceLabel(reference.date, now: now).lowercased()) · \(cost)"
    }

    @ViewBuilder
    private func placeholder(_ energy: any EnergyService) -> some View {
        switch (energy.health, energy.status) {
        case (.notConfigured, _):
            Text("À configurer")
                .font(TotemFont.bodyBold)
                .foregroundStyle(theme.colors.text)
            Text("Jeton Conso API et PRM dans Réglages")
                .font(TotemFont.caption)
                .foregroundStyle(theme.colors.textMuted)
        case (_, .failed(let message)), (_, .stale(let message)):
            Text(message)
                .font(TotemFont.caption)
                .foregroundStyle(theme.colors.textMuted)
                .lineLimit(3)
        default:
            Skeleton(height: 30)
            Skeleton(height: 14)
        }
    }

    private func isYesterday(_ summary: EnergySummary, now: Date) -> Bool {
        summary.day.date == services.environment.time.startOfDay(now, offsetDays: -1)
    }

    private func spokenSummary(_ energy: any EnergyService, now: Date, format: EnergyFormat) -> String {
        guard let summary = energy.summary else {
            if case .notConfigured = energy.health { return "Électricité : à configurer dans les Réglages" }
            return "Électricité : " + (energy.status.energyMessage ?? "chargement")
        }
        var parts = ["Électricité, \(format.dayLabel(summary.day.date, now: now).lowercased()) : \(format.format.decimal(summary.day.totalKWh)) kilowattheures"]
        if !summary.day.isComplete { parts.append("données partielles") }
        if let sentence = format.comparisonSentence(summary) { parts.append(sentence) }
        if !isYesterday(summary, now: now) { parts.append("veille pas encore publiée") }
        return parts.joined(separator: ", ")
    }
}

/// Écart en pour cent : vert si l'on consomme moins, orange si plus, atténué si la comparaison
/// porte sur une journée incomplète.
struct EnergyDeltaBadge: View {
    @Environment(\.theme) private var theme
    let percent: Double
    var isComparable = true
    let time: TimeContext

    var body: some View {
        let format = EnergyFormat(time: time)
        let tint = !isComparable ? theme.colors.textMuted : (percent > 0.5 ? theme.colors.warning : theme.colors.positive)
        HStack(spacing: 4) {
            Image(systemName: percent > 0.5 ? "arrow.up.right" : (percent < -0.5 ? "arrow.down.right" : "equal"))
                .font(.system(size: 12, weight: .bold))
            Text(format.signedPercent(percent))
                .font(TotemFont.bodyBold.monospacedDigit())
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(theme.colors.surface2, in: Capsule())
    }
}

extension FetchStatus {
    /// Message à afficher, s'il y en a un.
    var energyMessage: String? {
        switch self {
        case .stale(let text), .failed(let text): text
        case .idle, .loading, .loaded: nil
        }
    }
}
