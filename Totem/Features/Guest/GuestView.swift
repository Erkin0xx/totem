import SwiftUI

/// Provisoire (socle) : le lot Écrans ajoute le QR, les scènes, le lecteur et la sortie par code.
struct GuestView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 24) {
            Text("Bienvenue")
                .font(.system(size: 56, weight: .bold))
                .foregroundStyle(theme.colors.text)
            Button("Quitter le mode invité") {
                Task { try? await services.modes.deactivate(.guest) }
            }
            .buttonStyle(SurfaceButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
