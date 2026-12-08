import SwiftUI

/// Carte d'accueil « Ce week-end » : trois sorties, le vendredi et le samedi seulement. Ouvre la page
/// Quotidien. Se masque d'elle-même les autres jours ou sans sortie.
struct HomeOutingsCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    private static let maxRows = 3

    var body: some View {
        let service = services.outings
        let time = services.environment.time
        TimelineView(.periodic(from: .now, by: 900)) { context in
            let now = context.date
            if OutingRules.showsHomeCard(now: now, time: time), let window = service.window {
                let picks = OutingRules.picks(service.events, window: window, now: now, limit: Self.maxRows, time: time)
                if !picks.isEmpty {
                    Button {
                        services.router.show(.life)
                    } label: {
                        Card(padding: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    CardLabel("Ce week-end")
                                    Spacer(minLength: 8)
                                    DemoBadgeIfNeeded(mode: service.mode)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(theme.colors.textMuted)
                                }
                                ForEach(picks) { pick in
                                    OutingRow(pick: pick, now: now, time: time, compact: true)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Ouvre la page Quotidien")
                }
            }
        }
        .refreshesOutings(on: .home)
    }
}
