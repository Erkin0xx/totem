import SwiftUI

/// Carte d'accueil « Métro » : prochains passages de l'arrêt principal, perturbation en évidence.
/// Toute la carte ouvre la page Trajets, sans chevron. Cachée tant que Tisséo n'est pas configuré (clé et arrêt).
struct HomeTripsCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    /// Couples ligne et direction : une liste de quatre lignes au plus (spécification, carte pleine). Avec deux
    /// seulement, la carte resterait une demi-carte que le gabarit replie quand elle est seule dans sa colonne.
    private static let maxRows = 4

    var body: some View {
        let transit = services.transit
        Group {
            if TransitDisplayRules.showsHomeCard(health: transit.health, choices: transit.choices),
               let stop = transit.choices.first {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    content(transit: transit, stop: stop, now: context.date)
                }
            }
        }
        .refreshesTransit(on: .home, minimumInterval: TransitPolicy.homeInterval)
    }

    private func content(transit: any TransitService, stop: TransitStopChoice, now: Date) -> some View {
        let format = FrenchFormat(time: services.environment.time)
        let departures = transit.board?.departures ?? []
        let groups = TransitRules.groups(departures, stops: [stop], now: now)
        let disruption = Self.disruption(transit, stop: stop)
        return Button {
            services.router.show(.trips)
        } label: {
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        CardSymbol("tram.fill", label: "Métro, arrêt \(stop.stop.name)", isHeader: false)
                        Spacer(minLength: 8)
                        DemoBadgeIfNeeded(mode: transit.mode)
                    }
                    if let disruption {
                        HomeDisruptionLine(disruption: disruption)
                    }
                    if !groups.isEmpty {
                        ForEach(groups.prefix(Self.maxRows)) { group in
                            HomeDepartureRow(group: group, now: now, format: format)
                        }
                    } else if transit.board != nil {
                        Text("--")
                            .font(TotemFont.value)
                            .foregroundStyle(theme.colors.textMuted)
                            .accessibilityLabel("Aucun passage dans les prochaines heures")
                    } else if case .failed(let message) = transit.status {
                        Text(message)
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                            .lineLimit(2)
                    } else {
                        Skeleton(height: 30)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Ouvre la page Trajets")
    }

    /// Perturbation affichée par la carte, la plus importante des lignes suivies ; nil si la carte est cachée.
    static func disruption(_ transit: any TransitService) -> TransitDisruption? {
        guard TransitDisplayRules.showsHomeCard(health: transit.health, choices: transit.choices),
              let stop = transit.choices.first else { return nil }
        return disruption(transit, stop: stop)
    }

    private static func disruption(_ transit: any TransitService, stop: TransitStopChoice) -> TransitDisruption? {
        let departures = transit.board?.departures ?? []
        let lines = TransitRules.followedLines(stops: [stop], departures: departures)
        return TransitRules.relevantDisruptions(transit.board?.disruptions ?? [], lines: lines).first
    }
}

/// Un passage : pastille de ligne, destination sur une ligne (abrégée ou coupée après un mot entier si elle ne
/// tient pas, `TransitHomeRules`), minutes en valeur. Les passages suivants restent sur la page Trajets.
private struct HomeDepartureRow: View {
    @Environment(\.theme) private var theme
    let group: TransitGroup
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let name = group.destinationName.isEmpty ? group.line.name : group.destinationName
        HStack(alignment: .center, spacing: 10) {
            TransitLineBadge(line: group.line, size: 30)
            ViewThatFits(in: .horizontal) {
                ForEach(TransitHomeRules.nameCandidates(name), id: \.self) { candidate in
                    Text(candidate)
                        .lineLimit(1)
                }
            }
            .font(TotemFont.body)
            .foregroundStyle(theme.colors.text)
            Spacer(minLength: 8)
            if let first = group.departures.first {
                countdown(TransitHomeRules.countdown(first.date, now: now))
                    .fixedSize()
            }
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(name))
    }

    @ViewBuilder
    private func countdown(_ value: TransitHomeRules.Countdown) -> some View {
        switch value {
        case .imminent:
            Text("imminent")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.text)
        case .minutes(let minutes):
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(minutes)")
                    .font(TotemFont.value)
                    .tracking(theme.typography.valueTracking)
                    .foregroundStyle(theme.colors.text)
                Text("min")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
            }
        case .at(let date):
            Text(format.clock(date))
                .font(TotemFont.value)
                .tracking(theme.typography.valueTracking)
                .foregroundStyle(theme.colors.text)
        }
    }

    private func spoken(_ name: String) -> String {
        let times = group.departures.map { TransitRules.countdown($0.date, now: now, format: format) }
        return "Ligne \(group.line.shortName) vers \(name) : \(times.joined(separator: ", "))"
    }
}

/// Perturbation des lignes suivies, sur une ligne : picto en `danger` si elle est importante, sinon en `alerte`
/// (neutre si l'écran a déjà deux couleurs plus graves).
/// Le titre est en légende neutre (pas de couleur sémantique sous 17 pt) pour en montrer assez dans une colonne
/// de 284 pt, coupé après un mot entier s'il ne tient pas ; le message entier est sur la page Trajets.
private struct HomeDisruptionLine: View {
    @Environment(\.theme) private var theme
    @Environment(\.allowedTones) private var allowedTones
    let disruption: TransitDisruption

    var body: some View {
        let tint = theme.colors.color(HomeTones.disruption(disruption.importance), allowed: allowedTones,
                                      neutral: theme.colors.text)
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
            ViewThatFits(in: .horizontal) {
                ForEach(TransitHomeRules.disruptionCandidates(disruption.title), id: \.self) { candidate in
                    Text(candidate)
                        .lineLimit(1)
                }
            }
            .font(TotemFont.caption)
            .foregroundStyle(theme.colors.text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Perturbation : \(disruption.title)")
    }
}
