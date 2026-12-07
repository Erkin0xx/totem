import Foundation

/// Teintes de repli quand la pochette manque (fréquent en streaming) : stables pour un même titre.
enum ArtworkPalette {
    static func colors(for seed: String, preferredHex: String? = nil) -> (top: RGBColor, bottom: RGBColor) {
        if let preferredHex, let base = RGBColor(hex: preferredHex) {
            return (base, darker(base))
        }
        // FNV-1a : `hashValue` change d'un lancement à l'autre.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        let hue = Double(hash % 360) / 360
        let base = hsv(hue: hue, saturation: 0.55, value: 0.72)
        return (base, darker(base))
    }

    private static func darker(_ color: RGBColor) -> RGBColor {
        RGBColor(red: color.red * 0.45, green: color.green * 0.45, blue: color.blue * 0.45)
    }

    private static func hsv(hue: Double, saturation: Double, value: Double) -> RGBColor {
        let sector = hue * 6
        let index = Int(sector) % 6
        let f = sector - Double(Int(sector))
        let p = value * (1 - saturation)
        let q = value * (1 - saturation * f)
        let t = value * (1 - saturation * (1 - f))
        let (r, g, b): (Double, Double, Double) = switch index {
        case 0: (value, t, p)
        case 1: (q, value, p)
        case 2: (p, value, t)
        case 3: (p, q, value)
        case 4: (t, p, value)
        default: (value, p, q)
        }
        return RGBColor(red: r, green: g, blue: b)
    }
}
