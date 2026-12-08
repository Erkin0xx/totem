import CoreGraphics
import SwiftUI

/// Fond d'un thème, derrière les pages et les écrans dédiés.
enum ThemeBackdropStyle: Sendable {
    case plain
    /// Noir avec des lueurs grises très douces et un grain fin, pour que le verre ait quelque chose à flouter.
    case darkTexture
}

/// Texture du fond noir, calculée une fois en niveaux de gris puis gardée en mémoire.
/// Pas de `Canvas` ni de dégradés recomposés à chaque image : une seule image statique d'environ 800 Ko.
enum BackdropTexture {
    struct Glow: Sendable {
        /// Centre, en fraction de la largeur et de la hauteur.
        var x: Double
        var y: Double
        /// Rayon, en fraction de la largeur.
        var radius: Double
        /// Gain de luminosité au centre, sur 255.
        var gain: Double
    }

    static let width = 1024
    static let height = 768
    static let base: Double = 5
    static let grain: Double = 3.5
    static let glows: [Glow] = [
        Glow(x: 0.18, y: 0.12, radius: 0.55, gain: 20),
        Glow(x: 0.86, y: 0.88, radius: 0.50, gain: 15),
        Glow(x: 0.62, y: 0.30, radius: 0.30, gain: 7)
    ]

    /// Pixels en niveaux de gris, ligne par ligne. Déterministe : même graine, même texture.
    static func pixels(width: Int = width, height: Int = height, seed: UInt64 = 0x7074_6F74_656D) -> [UInt8] {
        var output = [UInt8](repeating: 0, count: width * height)
        var state = seed
        let w = Double(width)
        let h = Double(height)
        for row in 0..<height {
            let y = Double(row) / h
            for column in 0..<width {
                let x = Double(column) / w
                var value = base
                for glow in glows {
                    let dx = x - glow.x
                    let dy = (y - glow.y) * h / w
                    let distance2 = (dx * dx + dy * dy) / (glow.radius * glow.radius)
                    value += glow.gain * exp(-distance2 * 2.2)
                }
                // Générateur xorshift : rapide et reproductible, le grain n'a pas besoin de mieux.
                state ^= state << 13
                state ^= state >> 7
                state ^= state << 17
                let noise = (Double(state % 1000) / 999 - 0.5) * 2 * grain
                output[row * width + column] = UInt8(max(0, min(255, (value + noise).rounded())))
            }
        }
        return output
    }

    static func makeImage(_ bytes: [UInt8], width: Int = width, height: Int = height) -> CGImage? {
        guard bytes.count == width * height,
              let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    @MainActor private(set) static var cached: CGImage?

    /// Calcule la texture hors du fil principal au premier appel, puis la resservit.
    @MainActor static func load() async -> CGImage? {
        if let cached { return cached }
        let bytes = await Task.detached(priority: .utility) { pixels() }.value
        if cached == nil { cached = makeImage(bytes) }
        return cached
    }
}

/// Fond du thème actif, plein écran (ou dans son cadre pour un aperçu).
struct ThemeBackdrop: View {
    @Environment(\.theme) private var theme
    @State private var texture = BackdropTexture.cached
    var fullScreen = true

    var body: some View {
        switch theme.backdrop {
        case .plain:
            theme.colors.background.ignoresSafeArea(edges: fullScreen ? .all : [])
        case .darkTexture:
            theme.colors.background
                .overlay {
                    if let texture {
                        Image(decorative: texture, scale: 1)
                            .resizable()
                            .interpolation(.medium)
                            .scaledToFill()
                    }
                }
                .clipped()
                .ignoresSafeArea(edges: fullScreen ? .all : [])
                .accessibilityHidden(true)
                .task {
                    if texture == nil { texture = await BackdropTexture.load() }
                }
        }
    }
}
