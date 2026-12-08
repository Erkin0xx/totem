import CoreGraphics
import SwiftUI

/// Fond d'un thème, derrière les pages et les écrans dédiés.
enum ThemeBackdropStyle: Sendable {
    case plain
    /// Noir avec des lueurs grises très douces et un grain fin, pour que le verre ait quelque chose à flouter.
    case darkTexture
}

/// Texture du fond noir : deux lueurs radiales, un vignettage et un grain au pixel près, en niveaux de gris.
///
/// Calculée une fois à la taille réelle de l'écran (2048 x 1536 px sur l'iPad 6, 3 Mo en gris), gardée en mémoire
/// et affichée sans mise à l'échelle. Le grain (±3 niveaux) ne se voit pas à 2 m : il casse les bandes qu'un
/// dégradé de 6 à 36 niveaux ferait sur le LCD. Sous le niveau 8 environ, le rétroéclairage efface tout :
/// les lueurs montent donc d'une trentaine de niveaux, pas plus.
enum BackdropTexture {
    struct Glow: Sendable {
        /// Centre en points, dans un écran de 1024 x 768.
        var x: Double
        var y: Double
        var radius: Double
        /// Gain au centre, sur 255.
        var gain: Double
    }

    static let base: Double = 6
    static let glows: [Glow] = [
        Glow(x: 260, y: 100, radius: 760, gain: 30),
        Glow(x: 940, y: 830, radius: 560, gain: 20)
    ]
    static let vignetteCenter = (x: 512.0, y: 384.0)
    static let vignetteRadius: Double = 640
    static let vignetteStrength: Double = 0.45
    static let defaultSeed: UInt64 = 0x7074_6F74_656D

    /// Pixels en niveaux de gris, ligne par ligne. `scale` : pixels par point. Déterministe : même graine, même texture.
    static func pixels(widthPx: Int, heightPx: Int, scale: Double, seed: UInt64 = defaultSeed) -> [UInt8] {
        var output = [UInt8](repeating: 0, count: max(0, widthPx * heightPx))
        guard widthPx > 0, heightPx > 0, scale > 0 else { return output }
        var state = seed == 0 ? 1 : seed
        for row in 0..<heightPx {
            let y = (Double(row) + 0.5) / scale
            for column in 0..<widthPx {
                let x = (Double(column) + 0.5) / scale
                output[row * widthPx + column] = level(x: x, y: y, grain: grain(&state))
            }
        }
        return output
    }

    /// Niveau d'un point, en points d'écran, grain compris.
    static func level(x: Double, y: Double, grain: Int = 0) -> UInt8 {
        var value = base
        for glow in glows {
            let t = min(1, hypot(x - glow.x, y - glow.y) / glow.radius)
            value += glow.gain * (1 - t) * (1 - t)
        }
        let d = hypot(x - vignetteCenter.x, y - vignetteCenter.y) / vignetteRadius
        let t = min(1, max(0, (d - 0.55) / 0.45))
        value *= 1 - vignetteStrength * t * t * (3 - 2 * t)
        return UInt8(max(0, min(255, value.rounded() + Double(grain))))
    }

    /// Grain triangulaire de -3 à +3, par xorshift : rapide et reproductible, le grain n'a pas besoin de mieux.
    private static func grain(_ state: inout UInt64) -> Int {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Int(state & 3) + Int((state >> 2) & 3) - 3
    }

    static func makeImage(_ bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0, bytes.count == width * height,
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
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    @MainActor private static var cache: (key: Key, image: CGImage)?

    struct Key: Equatable, Sendable {
        var widthPx: Int
        var heightPx: Int
        var scale: Double
    }

    @MainActor static var cached: CGImage? { cache?.image }

    /// Calcule la texture hors du fil principal pour cette taille d'écran, puis la resservit.
    @MainActor static func load(_ key: Key) async -> CGImage? {
        if let cache, cache.key == key { return cache.image }
        let bytes = await Task.detached(priority: .utility) {
            pixels(widthPx: key.widthPx, heightPx: key.heightPx, scale: key.scale)
        }.value
        guard let image = makeImage(bytes, width: key.widthPx, height: key.heightPx) else { return nil }
        cache = (key, image)
        return image
    }
}

/// Fond du thème actif, plein écran (ou réduit dans son cadre pour un aperçu). Posé une seule fois derrière
/// les pages : il ne bouge pas pendant le balayage.
struct ThemeBackdrop: View {
    @Environment(\.theme) private var theme
    @Environment(\.displayScale) private var displayScale
    @State private var texture = BackdropTexture.cached
    var fullScreen = true

    var body: some View {
        switch theme.backdrop {
        case .plain:
            theme.colors.background.ignoresSafeArea(edges: fullScreen ? .all : [])
        case .darkTexture:
            GeometryReader { proxy in
                theme.colors.background
                    .overlay {
                        if let texture {
                            Image(decorative: texture, scale: displayScale)
                                .resizable()
                                .interpolation(fullScreen ? .none : .medium)
                                .scaledToFill()
                        }
                    }
                    .clipped()
                    .task(id: fullScreen ? key(proxy.size) : nil) {
                        if fullScreen, let key = key(proxy.size) {
                            texture = await BackdropTexture.load(key)
                        } else if texture == nil {
                            // Aperçu : la texture d'un écran de référence, réduite dans son cadre.
                            texture = await BackdropTexture.load(BackdropTexture.Key(
                                widthPx: Int(1024 * displayScale), heightPx: Int(768 * displayScale), scale: displayScale))
                        }
                    }
            }
            .ignoresSafeArea(edges: fullScreen ? .all : [])
            .accessibilityHidden(true)
        }
    }

    private func key(_ size: CGSize) -> BackdropTexture.Key? {
        guard size.width > 0, size.height > 0 else { return nil }
        return BackdropTexture.Key(widthPx: Int((size.width * displayScale).rounded()),
                                   heightPx: Int((size.height * displayScale).rounded()), scale: displayScale)
    }
}
