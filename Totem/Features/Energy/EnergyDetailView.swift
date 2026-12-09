import SwiftUI

/// Écran Énergie (maquette U5) : trois chiffres en haut (consommation, coût, puissance maximale),
/// la courbe de la veille par demi-heure, et la comparaison avec le même jour de la semaine précédente.
/// Linky ne publie que la veille : pas d'onglets Semaine ni Mois, faute de données.
struct EnergyDetailView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let energy = services.energy
        let time = services.environment.time
        FullScreenScaffold {
            FullScreenHeader(title: "Énergie") {
                BackPill { services.router.dismiss(.energy) }
            } trailing: {
                HStack(spacing: theme.space.grid) {
                    DemoBadgeIfNeeded(mode: energy.mode)
                    if let summary = energy.summary {
                        Text(FrenchFormat(time: time).longDate(summary.day.date))
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
        } content: {
            if let summary = energy.summary {
                content(summary, energy: energy, time: time)
            } else {
                emptyState(energy)
            }
        }
        .task { await services.energy.refresh() }
    }

    @ViewBuilder
    private func content(_ summary: EnergySummary, energy: any EnergyService, time: TimeContext) -> some View {
        let format = EnergyFormat(time: time)
        VStack(spacing: theme.space.gutter) {
            HStack(spacing: theme.space.gutter) {
                consumption(summary, format: format)
                EnergyStat(systemImage: "eurosign", caption: "Coût estimé", value: format.euros(summary.cost),
                           detail: "\(format.price(summary.pricePerKWh)), hors abonnement")
                peak(summary, format: format)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: theme.space.gutter) {
                chartCard(summary, time: time)
                    .frame(width: 620)
                EnergyNotesCard(summary: summary, message: energy.status.energyMessage, format: format)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func consumption(_ summary: EnergySummary, format: EnergyFormat) -> some View {
        let day = summary.day
        let reference = summary.reference.map { format.referenceLabel($0.date, now: services.environment.clock.now) }
        let trend = EnergyTrend.of(summary)
        let gap = summary.deltaPercent.map { "\(format.signedPercent($0)) vs \((reference ?? "").lowercased())" }
        return EnergyStat(
            systemImage: "bolt.fill",
            caption: "Consommation",
            value: format.kWh(day.totalKWh),
            valueIsMuted: !day.isComplete,
            detail: !day.isComplete ? format.missing(day.missingSlots) : gap,
            // Sans comparaison possible (semaine précédente incomplète), un sablier plutôt qu'un signe de tendance.
            detailSymbol: trend?.symbol ?? (!day.isComplete || gap != nil ? "hourglass" : nil),
            detailTint: tint(trend),
            spokenDetail: !day.isComplete ? format.missing(day.missingSlots) : format.comparisonSentence(summary)
        )
    }

    private func tint(_ trend: EnergyTrend?) -> Color? {
        switch trend {
        case .down: theme.colors.positive
        case .up: theme.colors.warning
        case .flat, nil: nil
        }
    }

    @ViewBuilder
    private func peak(_ summary: EnergySummary, format: EnergyFormat) -> some View {
        if let peak = summary.day.maxPowerW, let at = summary.day.maxPowerAt {
            EnergyStat(systemImage: "gauge.with.needle", caption: "Puissance maximale", value: format.power(peak),
                       detail: "De \(format.slot(at))", detailTint: theme.colors.warning)
        } else {
            EnergyStat(systemImage: "gauge.with.needle", caption: "Puissance maximale", value: "--",
                       valueIsMuted: true, detail: "Courbe de charge absente")
        }
    }

    private func chartCard(_ summary: EnergySummary, time: TimeContext) -> some View {
        let french = FrenchFormat(time: time)
        return Card {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                HStack(spacing: theme.space.iconGap) {
                    HStack(spacing: theme.space.iconGap) {
                        Image(systemName: "chart.bar.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(theme.colors.textMuted)
                            .accessibilityHidden(true)
                        Text(summary.day.hasCurve ? "Par demi-heure" : "Total de la journée")
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.text)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: theme.space.grid)
                    legend(summary, french: french)
                }
                if summary.day.hasCurve {
                    EnergyDayChart(summary: summary, time: time)
                } else {
                    EnergyTotalsChart(summary: summary, labels: (
                        french.relativeDay(summary.day.date, now: services.environment.clock.now),
                        summary.reference.map { french.relativeDay($0.date, now: services.environment.clock.now, short: true) } ?? ""
                    ), time: time)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity)
    }

    private func legend(_ summary: EnergySummary, french: FrenchFormat) -> some View {
        let now = services.environment.clock.now
        return HStack(spacing: theme.space.grid) {
            if summary.day.hasCurve, let reference = summary.reference {
                HStack(spacing: theme.space.iconGap) {
                    DashedLegendLine()
                    Text(french.relativeDay(reference.date, now: now, short: true))
                }
            }
            if summary.day.peakSlot != nil {
                HStack(spacing: theme.space.iconGap) {
                    RoundedRectangle(cornerRadius: 2).fill(theme.colors.warning).frame(width: 12, height: 12)
                    Text("Pic")
                }
            }
        }
        .font(TotemFont.caption)
        .foregroundStyle(theme.colors.textMuted)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func emptyState(_ energy: any EnergyService) -> some View {
        Card {
            VStack(alignment: .leading, spacing: theme.space.gutter) {
                switch (energy.health, energy.status) {
                case (.notConfigured(let message), _):
                    Text("Conso API n'est pas encore configuré.")
                        .font(TotemFont.title)
                        .foregroundStyle(theme.colors.text)
                    Text(message)
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Ouvrir les Réglages") { services.router.presentSettings(.energy) }
                        .buttonStyle(PrimaryButtonStyle(minHeight: theme.space.minTouch))
                case (_, .failed(let message)), (_, .stale(let message)):
                    ErrorNote(message: message) {
                        Task { await services.energy.refresh() }
                    }
                default:
                    Skeleton(height: 120)
                }
                Text("Linky : données de la veille, publiées au mieux le lendemain.")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textTertiary)
            }
        }
        .frame(maxWidth: 620, alignment: .leading)
    }
}

/// Chiffre de l'écran Énergie : picto, valeur lisible à 3 m avec son unité, une ligne de détail.
struct EnergyStat: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    /// Lu par VoiceOver : le picto tient lieu de titre.
    let caption: String
    let value: String
    var valueIsMuted = false
    var detail: String?
    var detailSymbol: String?
    var detailTint: Color?
    /// Détail lu par VoiceOver s'il diffère de l'affiché (phrase de comparaison au lieu de « −11 % vs lun. 30 »).
    var spokenDetail: String?

    var body: some View {
        let parts = EnergyFormat.valueAndUnit(value)
        Card {
            VStack(alignment: .leading, spacing: theme.space.iconGap) {
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(parts.value)
                        .font(TotemFont.value)
                        .tracking(theme.typography.valueTracking)
                        .foregroundStyle(valueIsMuted ? theme.colors.textMuted : theme.colors.text)
                    if !parts.unit.isEmpty {
                        Text(parts.unit)
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                }
                .lineLimit(1)
                if let detail {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if let detailSymbol {
                            Image(systemName: detailSymbol)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(detailTint ?? theme.colors.textTertiary)
                        }
                        Text(detail)
                            .foregroundStyle(detailTint ?? theme.colors.textMuted)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(TotemFont.body)
                }
            }
            // Les trois chiffres d'une rangée gardent la même hauteur, avec ou sans ligne de détail.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(caption) : \(value)\((spokenDetail ?? detail).map { ", \($0)" } ?? "")")
    }
}

/// Colonne de droite : le même jour de la semaine précédente, puis ce qu'il faut savoir des données.
private struct EnergyNotesCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let summary: EnergySummary
    let message: String?
    let format: EnergyFormat

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                Image(systemName: "calendar")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .accessibilityLabel("Semaine précédente")
                    .accessibilityAddTraits(.isHeader)
                if let reference = summary.reference {
                    let parts = EnergyFormat.valueAndUnit(format.kWh(reference.totalKWh))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(parts.value)
                                .font(TotemFont.value)
                                .tracking(theme.typography.valueTracking)
                                .foregroundStyle(theme.colors.text)
                            Text(parts.unit)
                                .font(TotemFont.body)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                        Text(format.format.longDate(reference.date))
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                        if let delta = summary.deltaKWh, summary.isComparable {
                            let day = format.dayLabel(summary.day.date, now: services.environment.clock.now)
                            Text("\(format.signedKWh(delta)) \(day.lowercased())")
                                .font(TotemFont.body)
                                .foregroundStyle(theme.colors.text)
                        }
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(format.format.longDate(reference.date)) : \(format.kWh(reference.totalKWh))")
                } else {
                    Text("Pas de données la semaine précédente")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(notes, id: \.self) { note in
                    HStack(alignment: .firstTextBaseline, spacing: theme.space.iconGap) {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundStyle(theme.colors.warning)
                            .accessibilityHidden(true)
                        Text(note)
                            .foregroundStyle(theme.colors.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(TotemFont.body)
                    .padding(.top, theme.space.iconGap)
                }
                Spacer(minLength: 0)
                Text("Linky : données de la veille, publiées au mieux le lendemain.")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity)
    }

    private var notes: [String] {
        var notes: [String] = []
        if let message { notes.append(message) }
        if !summary.day.hasCurve {
            notes.append("Courbe de charge non activée : à demander dans l'espace client Enedis.")
        } else if !summary.day.isComplete {
            notes.append("Le total ne couvre qu'une partie de la journée.")
        }
        if summary.reference != nil, !summary.isComparable, summary.day.isComplete {
            notes.append("Comparaison sur une journée incomplète.")
        }
        return notes
    }
}
