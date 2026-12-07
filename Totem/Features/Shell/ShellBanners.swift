import SwiftUI

/// Bandeaux transverses : pont Hue injoignable, profil de signature qui expire.
struct ShellBanners: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 8) {
            if case .unreachable(let message) = services.hue.connection {
                Banner(systemImage: "lightbulb.slash", message: message)
            }
            signingBanner
        }
        .allowsHitTesting(false)
    }

    /// Réévalué seulement aux instants où le texte peut changer (J-2, minuits, expiration).
    private var signingBanner: some View {
        let expiration = services.signing.expirationDate
        let dates = SigningRules.bannerRefreshDates(expiration: expiration,
                                                    now: services.environment.clock.now,
                                                    time: services.environment.time)
        return TimelineView(.explicit(dates)) { _ in
            if let message = SigningRules.bannerMessage(expiration: expiration,
                                                        now: services.environment.clock.now,
                                                        format: FrenchFormat(time: services.environment.time)) {
                Banner(systemImage: "exclamationmark.triangle.fill", message: message, tint: theme.colors.danger)
            }
        }
    }
}
