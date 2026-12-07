import SwiftUI

/// Vue jour de la veille, façon Engie : courbe par demi-heure, total, coût estimé, puissance
/// maximale et comparaison avec le même jour de la semaine précédente.
struct EnergyDetailView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let energy = services.energy
        let now = services.environment.clock.now
        let time = services.environment.time
        VStack(alignment: .leading, spacing: theme.space.section) {
            header(energy)
            if let summary = energy.summary {
                content(summary, energy: energy, now: now, time: time)
            } else {
                emptyState(energy)
            }
        }
        .padding(.horizontal, theme.space.screen)
        .padding(.top, 16)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { await services.energy.refresh() }
    }

    private func header(_ energy: any EnergyService) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Énergie")
                .font(TotemFont.pageTitle)
                .foregroundStyle(theme.colors.text)
                .accessibilityAddTraits(.isHeader)
            DemoBadgeIfNeeded(mode: energy.mode)
            Spacer()
            Button {
                services.router.dismiss(.energy)
            } label: {
                Label("Fermer", systemImage: "xmark")
            }
            .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
            .accessibilityHint("Revient à l'accueil")
        }
        .frame(height: 60)
    }

    @ViewBuilder
    private func content(_ summary: EnergySummary, energy: any EnergyService, now: Date, time: TimeContext) -> some View {
        let format = EnergyFormat(time: time)
        let french = FrenchFormat(time: time)
        VStack(alignment: .leading, spacing: 4) {
            Text(french.longDate(summary.day.date))
                .font(TotemFont.sectionTitle)
                .foregroundStyle(theme.colors.text)
            Text("Données de la veille, publiées au mieux le lendemain.")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
        }
        if let message = energy.status.energyMessage {
            notice(message, systemImage: "clock.arrow.circlepath")
        }
        stats(summary, format: format, now: now)
        Card {
            VStack(alignment: .leading, spacing: 14) {
                legend(summary, french: french)
                if summary.day.hasCurve {
                    EnergyDayChart(summary: summary, time: time)
                } else {
                    EnergyTotalsChart(summary: summary, labels: (
                        french.longDate(summary.day.date),
                        summary.reference.map { french.longDate($0.date) } ?? ""
                    ), time: time)
                }
                footnote(summary, format: format)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func stats(_ summary: EnergySummary, format: EnergyFormat, now: Date) -> some View {
        HStack(spacing: theme.space.grid) {
            EnergyStat(
                caption: "Consommation",
                value: format.kWh(summary.day.totalKWh),
                detail: summary.day.isComplete ? "Journée entière" : format.missing(summary.day.missingSlots),
                detailTint: summary.day.isComplete ? nil : theme.colors.warning
            )
            EnergyStat(
                caption: "Coût estimé",
                value: format.euros(summary.cost),
                detail: "\(format.price(summary.pricePerKWh)), hors abonnement"
            )
            if let peak = summary.day.maxPowerW, let at = summary.day.maxPowerAt {
                EnergyStat(caption: "Puissance maximale", value: format.power(peak), detail: "De \(format.slot(at))")
            } else {
                EnergyStat(caption: "Puissance maximale", value: "Inconnue", detail: "Courbe de charge absente")
            }
            comparisonStat(summary, format: format, now: now)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func comparisonStat(_ summary: EnergySummary, format: EnergyFormat, now: Date) -> some View {
        if let reference = summary.reference, let percent = summary.deltaPercent, let delta = summary.deltaKWh {
            let tint = !summary.isComparable ? theme.colors.textMuted : (percent > 0.5 ? theme.colors.warning : theme.colors.positive)
            EnergyStat(
                caption: "Vs \(FrenchFormat(time: services.environment.time).longDate(reference.date).lowercased())",
                value: format.signedPercent(percent),
                detail: summary.isComparable ? "\(format.signedKWh(delta)), \(format.kWh(reference.totalKWh)) ce jour-là" : "Comparaison sur données partielles",
                valueTint: tint
            )
            .accessibilityLabel(format.comparisonSentence(summary) ?? "")
        } else {
            EnergyStat(caption: "Semaine précédente", value: "Indisponible", detail: "Pas de données ce jour-là")
        }
    }

    private func legend(_ summary: EnergySummary, french: FrenchFormat) -> some View {
        HStack(spacing: 20) {
            Text(summary.day.hasCurve ? "Puissance moyenne par demi-heure" : "Total de la journée")
                .font(TotemFont.bodyBold)
                .foregroundStyle(theme.colors.text)
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(theme.colors.accent).frame(width: 14, height: 14)
                Text(french.longDate(summary.day.date))
            }
            if let reference = summary.reference {
                HStack(spacing: 8) {
                    if summary.day.hasCurve {
                        DashedLegendLine()
                    } else {
                        RoundedRectangle(cornerRadius: 2).fill(theme.colors.surface3).frame(width: 14, height: 14)
                    }
                    Text(french.longDate(reference.date))
                }
            }
        }
        .font(TotemFont.caption)
        .foregroundStyle(theme.colors.textMuted)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func footnote(_ summary: EnergySummary, format: EnergyFormat) -> some View {
        if !summary.day.hasCurve {
            Text("Courbe de charge non activée : seul le total journalier est connu. Activer la collecte de la consommation horaire dans l'espace client Enedis.")
                .font(TotemFont.caption)
                .foregroundStyle(theme.colors.textMuted)
        } else if !summary.day.isComplete {
            Text("\(format.missing(summary.day.missingSlots)) : le total ne couvre qu'une partie de la journée.")
                .font(TotemFont.caption)
                .foregroundStyle(theme.colors.warning)
        }
    }

    private func notice(_ message: String, systemImage: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
            Text(message)
        }
        .font(TotemFont.bodyBold)
        .foregroundStyle(theme.colors.warning)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(theme.colors.surface, in: .rect(cornerRadius: theme.shape.controlRadius))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func emptyState(_ energy: any EnergyService) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                switch (energy.health, energy.status) {
                case (.notConfigured(let message), _):
                    Text("Conso API n'est pas encore configuré.")
                        .font(TotemFont.sectionTitle)
                        .foregroundStyle(theme.colors.text)
                    Text(message)
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                    Button("Ouvrir les Réglages") { services.router.present(.settings) }
                        .buttonStyle(PrimaryButtonStyle(minHeight: theme.space.minTouch))
                case (_, .failed(let message)), (_, .stale(let message)):
                    ErrorNote(message: message) {
                        Task { await services.energy.refresh() }
                    }
                default:
                    Skeleton(height: 120)
                }
                Text("Données de la veille, publiées au mieux le lendemain.")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
            }
        }
    }
}

/// Tuile chiffrée de l'écran Énergie.
struct EnergyStat: View {
    @Environment(\.theme) private var theme
    let caption: String
    let value: String
    var detail: String?
    var valueTint: Color?
    var detailTint: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(caption)
                .font(TotemFont.captionBold)
                .foregroundStyle(theme.colors.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(TotemFont.pillValue)
                .foregroundStyle(valueTint ?? theme.colors.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let detail {
                Text(detail)
                    .font(TotemFont.caption)
                    .foregroundStyle(detailTint ?? theme.colors.textMuted)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.colors.surface, in: .rect(cornerRadius: theme.shape.controlRadius))
        .accessibilityElement(children: .combine)
    }
}
