import SwiftUI

/// QR code du Wi-Fi invités en fenêtre surgissante au-dessus de la page, ouverte depuis la barre de navigation.
/// Un toucher à côté la ferme. Fenêtre opaque, jamais de verre : elle recouvre du contenu.
struct WifiQRPopup: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let close: () -> Void

    var body: some View {
        let wifi = GuestWifi.current(services)
        ZStack {
            Rectangle()
                .fill(Color.black.opacity(0.55))
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityElement()
                .accessibilityLabel("Fermer le QR code du Wi-Fi")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { close() }
            Group {
                if let payload = wifi.payload {
                    HStack(spacing: 40) {
                        QRCodeView(payload: payload, side: 300)
                        WifiCredentials(wifi: wifi)
                            .frame(width: 300, alignment: .leading)
                    }
                } else {
                    notConfigured
                }
            }
            .padding(40)
            .background(theme.colors.elevated, in: RoundedRectangle(cornerRadius: theme.shape.cardRadius,
                                                                    style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous)
                    .strokeBorder(theme.colors.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topTrailing) {
                RoundIconButton(systemImage: "xmark", label: "Fermer", kind: .secondary, diameter: 44, action: close)
                    .padding(8)
            }
            .contentShape(RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { close() }
        }
        .ignoresSafeArea()
    }

    private var notConfigured: some View {
        VStack(spacing: 20) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 64, weight: .medium))
                .foregroundStyle(theme.colors.textMuted)
                .accessibilityHidden(true)
            Text("Wi-Fi invités à configurer")
                .font(TotemFont.title)
                .foregroundStyle(theme.colors.text)
            Text("À renseigner dans Réglages, Invités.")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
            Button("Ouvrir les réglages") {
                close()
                services.router.presentSettings(SettingsRoute(.guests, target: .wifi))
            }
            .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
        }
        .frame(width: 420)
    }
}
