import SwiftUI

/// Provisoire (socle) : le lot Écrans écrit la routine en étapes et le résumé du lendemain.
struct GoodNightView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 24) {
            Text("Bonne nuit")
                .font(.system(size: 56, weight: .bold))
                .foregroundStyle(theme.colors.text)
            Button("Fermer") {
                Task { try? await services.modes.deactivate(.goodNight) }
            }
            .buttonStyle(SurfaceButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
