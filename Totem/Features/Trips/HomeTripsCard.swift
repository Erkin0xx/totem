import SwiftUI

/// Carte d'accueil « Métro » : prochains passages de l'arrêt principal, perturbation en évidence.
/// Ouvre la page Trajets. Cachée tant que Tisséo n'est pas configuré (clé et arrêt).
struct HomeTripsCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    /// Deux couples ligne et direction tiennent dans la colonne de droite de l'accueil.
    private static let maxRows = 2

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
        let lines = TransitRules.followedLines(stops: [stop], departures: departures)
        let disruption = TransitRules.relevantDisruptions(transit.board?.disruptions ?? [], lines: lines).first
        return Button {
            services.router.show(.trips)
        } label: {
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        CardLabel(stop.stop.name)
                        Spacer(minLength: 8)
                        DemoBadgeIfNeeded(mode: transit.mode)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.colors.textMuted)
                    }
                    if let disruption, disruption.importance == .important {
                        TransitDisruptionRow(disruption: disruption, showsContent: false)
                    }
                    if !groups.isEmpty {
                        ForEach(groups.prefix(Self.maxRows)) { group in
                            TransitGroupRow(group: group, now: now, format: format, compact: true)
                        }
                    } else if transit.board != nil {
                        Text("Aucun passage dans les prochaines heures")
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                    } else if case .failed(let message) = transit.status {
                        Text(message)
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                            .lineLimit(2)
                    } else {
                        Skeleton(height: 30)
                    }
                    if let disruption, disruption.importance == .normal {
                        Label(disruption.title, systemImage: "exclamationmark.triangle.fill")
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.warning)
                            .lineLimit(1)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Ouvre la page Trajets")
    }
}
