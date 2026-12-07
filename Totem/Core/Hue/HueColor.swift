import Foundation

/// Point de chromaticité CIE 1931.
struct HueXY: Hashable, Sendable {
    var x: Double
    var y: Double

    /// Blanc D65, renvoyé pour le noir (aucune chromaticité).
    static let d65 = HueXY(x: 0.3127, y: 0.329)
}

struct ColorPreset: Identifiable, Hashable, Sendable {
    let name: String
    let hex: String
    var id: String { hex }
}

/// Conversions de couleur des lampes. La luminosité ne passe jamais par xy : elle part dans `dimming`.
enum HueColor {
    static let presets: [ColorPreset] = [
        ColorPreset(name: "Blanc chaud", hex: "#FFC46B"),
        ColorPreset(name: "Blanc doux", hex: "#FFE9C4"),
        ColorPreset(name: "Corail", hex: "#FF7A59"),
        ColorPreset(name: "Rose", hex: "#FF5C93"),
        ColorPreset(name: "Violet", hex: "#A78BFA"),
        ColorPreset(name: "Bleu", hex: "#5AA9FF"),
    ]

    /// `#RRGGBB` vers xy, arrondi à 4 décimales ; nil si le texte n'est pas une couleur.
    static func hexToXy(_ hex: String) -> HueXY? {
        guard let rgb = RGBColor(hex: hex) else { return nil }
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linear(rgb.red), g = linear(rgb.green), b = linear(rgb.blue)
        let x = 0.4124564 * r + 0.3575761 * g + 0.1804375 * b
        let y = 0.2126729 * r + 0.7151522 * g + 0.072175 * b
        let z = 0.0193339 * r + 0.119192 * g + 0.9503041 * b
        let sum = x + y + z
        guard sum > 0 else { return .d65 }
        return HueXY(x: round4(x / sum), y: round4(y / sum))
    }

    /// xy vers `#RRGGBB` majuscule, à pleine luminosité (le canal le plus fort vaut 255).
    static func xyToHex(_ xy: HueXY) -> String {
        guard xy.y > 0.0001 else { return "#FFFFFF" }
        let bigX = xy.x / xy.y
        let bigZ = (1 - xy.x - xy.y) / xy.y
        var r = 3.2404542 * bigX - 1.5371385 - 0.4985314 * bigZ
        var g = -0.969266 * bigX + 1.8760108 + 0.041556 * bigZ
        var b = 0.0556434 * bigX - 0.2040259 + 1.0572252 * bigZ
        r = max(0, r); g = max(0, g); b = max(0, b)
        let peak = max(r, g, b)
        guard peak > 0 else { return "#FFFFFF" }
        func gamma(_ v: Double) -> Double {
            v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055
        }
        return hex(gamma(r / peak) * 255, gamma(g / peak) * 255, gamma(b / peak) * 255)
    }

    static func clampMirek(_ mirek: Double) -> Int {
        min(HueLimits.mirekMax, max(HueLimits.mirekMin, Int(jsRound(mirek))))
    }

    static func clampMirek(_ mirek: Int) -> Int {
        clampMirek(Double(mirek))
    }

    static func kelvin(mirek: Int) -> Int {
        Int(jsRound(1_000_000 / Double(max(1, mirek))))
    }

    /// Couleur approchée d'un blanc (approximation de Tanner Helland).
    static func mirekToHex(_ mirek: Int) -> String {
        let t = 1_000_000 / Double(max(1, mirek)) / 100
        let r, g, b: Double
        if t <= 66 {
            r = 255
            g = 99.4708025861 * log(t) - 161.1195681661
            b = t <= 19 ? 0 : 138.5177312231 * log(t - 10) - 305.0447927307
        } else {
            r = 329.698727446 * pow(t - 60, -0.1332047592)
            g = 288.1221695283 * pow(t - 60, -0.0755148492)
            b = 255
        }
        return hex(r, g, b)
    }

    /// Même couleur, sans tenir compte de la casse ; faux si l'une manque.
    static func sameColor(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return false }
        return a.uppercased() == b.uppercased()
    }

    /// Couleurs proches en chromaticité : un préréglage reste reconnu après l'aller-retour par xy du pont.
    static func isClose(_ a: String?, _ b: String?, tolerance: Double = 0.01) -> Bool {
        guard let a, let b, let first = hexToXy(a), let second = hexToXy(b) else { return false }
        return abs(first.x - second.x) <= tolerance && abs(first.y - second.y) <= tolerance
    }

    private static func round4(_ value: Double) -> Double {
        jsRound(value * 10_000) / 10_000
    }

    private static func hex(_ r: Double, _ g: Double, _ b: Double) -> String {
        func channel(_ v: Double) -> Int {
            guard v.isFinite else { return 0 }
            return Int(min(255, max(0, jsRound(v))))
        }
        return String(format: "#%02X%02X%02X", channel(r), channel(g), channel(b))
    }
}
