import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// QR code généré par Core Image, correction M, agrandi au plus proche voisin pour des modules nets.
@MainActor
enum WifiQRCode {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])
    /// Un module devient un carré de 12 pixels : l'image reste petite, l'affichage l'agrandit sans lissage.
    private static let moduleScale: CGFloat = 12

    static func image(for payload: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.samplingNearest().transformed(by: CGAffineTransform(scaleX: moduleScale, y: moduleScale))
        return context.createCGImage(scaled, from: scaled.extent)
    }
}

/// QR noir sur blanc avec sa marge blanche, lisible sur le thème noir.
struct QRCodeView: View {
    let payload: String
    var side: CGFloat
    var label = "QR code du Wi-Fi invités"
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
            } else {
                Color.white
            }
        }
        .task(id: payload) { image = WifiQRCode.image(for: payload) }
        .frame(width: side, height: side)
        .padding(side * 0.06)
        .background(Color.white, in: .rect(cornerRadius: 16))
        .accessibilityLabel(label)
    }
}

/// SSID et mot de passe du Wi-Fi invités, lus dans les réglages et le trousseau.
struct GuestWifi: Equatable {
    var ssid: String
    var password: String?

    var payload: String? { WifiQRPayload.make(ssid: ssid, password: password) }

    @MainActor
    static func current(_ services: AppServices) -> GuestWifi {
        GuestWifi(ssid: services.settings.value.screens.guestWifiSSID,
                  password: services.environment.secrets.string(for: .guestWifiPassword))
    }
}
