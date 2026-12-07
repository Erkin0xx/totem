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
            if let expiration = services.signing.expirationDate,
               expiration.timeIntervalSince(services.environment.clock.now) < 2 * 86_400 {
                Banner(systemImage: "exclamationmark.triangle.fill",
                       message: "Le profil de Totem expire \(FrenchFormat(time: services.environment.time).relativeDay(expiration, now: services.environment.clock.now).lowercased()). Réinstaller avec SideStore.",
                       tint: theme.colors.danger)
            }
        }
        .allowsHitTesting(false)
    }
}
