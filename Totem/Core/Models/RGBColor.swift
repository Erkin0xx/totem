import Foundation

/// Couleur sRGB lue depuis `#RRGGBB`. Les couleurs des lampes sont des données, pas des jetons du thème.
struct RGBColor: Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init?(hex: String) {
        let trimmed = hex.trimmingCharacters(in: .whitespaces)
        guard trimmed.count == 7, trimmed.first == "#",
              let value = UInt32(trimmed.dropFirst(), radix: 16) else { return nil }
        red = Double((value >> 16) & 0xFF) / 255
        green = Double((value >> 8) & 0xFF) / 255
        blue = Double(value & 0xFF) / 255
    }

    var hex: String {
        func channel(_ value: Double) -> Int { Int(jsRound(min(1, max(0, value)) * 255)) }
        return String(format: "#%02X%02X%02X", channel(red), channel(green), channel(blue))
    }

    /// Luminance relative WCAG.
    var luminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

enum Ink: Sendable {
    case dark, light
}

/// Encre lisible sur une couleur de lampe : sombre si la luminance dépasse 0,3 ou si la couleur est illisible.
func ink(for hex: String?) -> Ink {
    guard let hex, let color = RGBColor(hex: hex) else { return .dark }
    return color.luminance > 0.3 ? .dark : .light
}
