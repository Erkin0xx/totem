import SwiftUI

struct ThemeColors: Sendable {
    var background: Color
    var surface: Color
    var surface2: Color
    var surface3: Color
    var text: Color
    var textMuted: Color
    var border: Color
    var primary: Color
    var primaryText: Color
    var accent: Color
    var positive: Color
    var warning: Color
    var danger: Color
    var track: Color
    var tileOn: Color
    var tileOff: Color
    var tileOffIcon: Color
    var tileOffText: Color
    var knob: Color
    var inkDark: Color
    var inkLight: Color
}

struct ThemeShape: Sendable {
    var cardRadius: CGFloat = 22
    var controlRadius: CGFloat = 16
}

struct ThemeSpacing: Sendable {
    var screen: CGFloat = 28
    var column: CGFloat = 20
    var section: CGFloat = 18
    var grid: CGFloat = 12
    var cardPadding: CGFloat = 20
    /// Cible tactile minimale, lisible et touchable à 2 m (CDC : 60 pt).
    var minTouch: CGFloat = 60
}

struct ThemeShadow: Sendable {
    var color: Color
    var radius: CGFloat
    var y: CGFloat
}

/// Un style complet. Les écrans ne lisent que `@Environment(\.theme)`, jamais une couleur en dur :
/// ajouter un style revient à ajouter une instance dans `Theme.all`.
struct Theme: Identifiable, Sendable {
    let id: String
    let name: String
    let summary: String
    let colorScheme: ColorScheme
    let colors: ThemeColors
    var shape = ThemeShape()
    var space = ThemeSpacing()
    let knobShadow: ThemeShadow

    static let all: [Theme] = [.maison, .maisonClaire]

    static func resolve(_ id: String) -> Theme {
        all.first { $0.id == id } ?? .maison
    }

    static let maison = Theme(
        id: "maison",
        name: "Maison",
        summary: "Noir profond, cartes gris anthracite. Confortable la nuit.",
        colorScheme: .dark,
        colors: ThemeColors(
            background: Color(hex: 0x000000),
            surface: Color(hex: 0x1C1C1E),
            surface2: Color(hex: 0x2C2C2E),
            surface3: Color(hex: 0x3A3A3C),
            text: Color(hex: 0xFFFFFF),
            textMuted: Color(hex: 0xA1A1A8),
            border: Color.white.opacity(0.08),
            primary: Color(hex: 0xFFFFFF),
            primaryText: Color(hex: 0x000000),
            accent: Color(hex: 0x0A84FF),
            positive: Color(hex: 0x30D158),
            warning: Color(hex: 0xFF9F0A),
            danger: Color(hex: 0xFF453A),
            track: Color(hex: 0x3A3A3C),
            tileOn: Color(hex: 0x2C2C2E),
            tileOff: Color(hex: 0x141416),
            tileOffIcon: Color(hex: 0x2C2C2E),
            tileOffText: Color(hex: 0xA1A1A8),
            knob: Color(hex: 0xFFFFFF),
            inkDark: Color(hex: 0x1C1C1E),
            inkLight: Color(hex: 0xFFFFFF)
        ),
        knobShadow: ThemeShadow(color: .black.opacity(0.5), radius: 2, y: 1)
    )

    /// Preuve que le système accepte un second style.
    static let maisonClaire = Theme(
        id: "maison-claire",
        name: "Maison claire",
        summary: "Fond gris perle, cartes blanches. Pour la journée.",
        colorScheme: .light,
        colors: ThemeColors(
            background: Color(hex: 0xF2F2F7),
            surface: Color(hex: 0xFFFFFF),
            surface2: Color(hex: 0xF2F2F7),
            surface3: Color(hex: 0xE5E5EA),
            text: Color(hex: 0x1C1C1E),
            textMuted: Color(hex: 0x6E6E73),
            border: Color.black.opacity(0.06),
            primary: Color(hex: 0x1C1C1E),
            primaryText: Color(hex: 0xFFFFFF),
            accent: Color(hex: 0x007AFF),
            positive: Color(hex: 0x1F7A35),
            warning: Color(hex: 0xB25000),
            danger: Color(hex: 0xD70015),
            track: Color(hex: 0xE5E5EA),
            tileOn: Color(hex: 0xFFFFFF),
            tileOff: Color(hex: 0xE5E5EA),
            tileOffIcon: Color(hex: 0xD1D1D6),
            tileOffText: Color(hex: 0x636366),
            knob: Color(hex: 0xFFFFFF),
            inkDark: Color(hex: 0x1C1C1E),
            inkLight: Color(hex: 0xFFFFFF)
        ),
        knobShadow: ThemeShadow(color: .black.opacity(0.25), radius: 2.5, y: 2)
    )
}

extension EnvironmentValues {
    @Entry var theme: Theme = .maison
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// Couleur de données (lampe, calendrier) ; nil si le texte n'est pas un `#RRGGBB`.
    init?(hexString: String?) {
        guard let hexString, let rgb = RGBColor(hex: hexString) else { return nil }
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}

extension Theme {
    func ink(for hex: String?) -> Color {
        switch Totem.ink(for: hex) {
        case .dark: colors.inkDark
        case .light: colors.inkLight
        }
    }
}
