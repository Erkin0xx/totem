import SwiftUI

/// Provisoire (socle) : le lot Écrans génère le QR (Core Image) depuis le SSID et le mot de passe du trousseau.
struct WifiQRView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "qrcode")
                .font(.system(size: 200))
                .foregroundStyle(theme.colors.text)
            Text("Wi-Fi invités")
                .font(TotemFont.pageTitle)
                .foregroundStyle(theme.colors.text)
            Button("Fermer") { services.router.dismiss(.wifiQR) }
                .buttonStyle(SurfaceButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
