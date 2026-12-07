import SwiftUI

/// QR code du Wi-Fi invités en plein écran, ouvert d'un toucher depuis le profil.
struct WifiQRView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    /// Fourni quand le QR est présenté localement (depuis les Réglages) plutôt que par le routeur.
    var onClose: (() -> Void)?

    var body: some View {
        let wifi = GuestWifi.current(services)
        ZStack(alignment: .topTrailing) {
            Group {
                if let payload = wifi.payload {
                    HStack(spacing: 56) {
                        QRCodeView(payload: payload, side: 440)
                        WifiCredentials(wifi: wifi, large: true)
                            .frame(maxWidth: 380, alignment: .leading)
                    }
                } else {
                    notConfigured
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            RoundIconButton(systemImage: "xmark", label: "Fermer") {
                if let onClose { onClose() } else { services.router.dismiss(.wifiQR) }
            }
            .padding(.top, 16)
            .padding(.trailing, 16)
        }
    }

    private var notConfigured: some View {
        VStack(spacing: 20) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 72, weight: .medium))
                .foregroundStyle(theme.colors.textMuted)
                .accessibilityHidden(true)
            Text("Wi-Fi invités à configurer")
                .font(TotemFont.pageTitle)
                .foregroundStyle(theme.colors.text)
            Text("Renseigne le nom du réseau et son mot de passe dans Réglages, Wi-Fi invités.")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
            Button("Ouvrir les réglages") {
                if let onClose { onClose() } else { services.router.present(.settings) }
            }
            .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
        }
    }
}

/// Réseau et mot de passe en clair à côté du QR, pour qui préfère les saisir.
struct WifiCredentials: View {
    @Environment(\.theme) private var theme
    let wifi: GuestWifi
    var large = false

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 22 : 14) {
            Text("Wi-Fi invités")
                .font(large ? .system(size: 40, weight: .bold) : TotemFont.sectionTitle)
                .foregroundStyle(theme.colors.text)
                .accessibilityAddTraits(.isHeader)
            Text("Vise le code avec l'appareil photo du téléphone.")
                .font(large ? .system(size: 18) : TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            field("Réseau", wifi.ssid)
            if let password = wifi.password, !password.isEmpty {
                field("Mot de passe", password)
            } else {
                field("Mot de passe", "Aucun")
            }
        }
    }

    private func field(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            CardLabel(label)
            Text(value)
                .font(.system(size: large ? 30 : 22, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.colors.text)
                .textSelection(.enabled)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }
}
