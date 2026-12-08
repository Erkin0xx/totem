import SwiftUI

struct ThemeColors: Sendable {
    var background: Color
    /// Aplat translucide de premier niveau (pastilles, capsules posées sur le fond).
    var surface: Color
    var surface2: Color
    var surface3: Color
    /// Fond opaque des fenêtres qui recouvrent du contenu (popovers, étiquettes sur une carte).
    var elevated: Color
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
    var cardRadius: CGFloat = 28
    var controlRadius: CGFloat = 18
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

/// Disposition des pages propre à un thème. Chaque cas a sa vue d'entrée (`ThemedPage`, `ThemedScreen`).
enum ThemeLayout: String, Sendable {
    /// Pages actuelles, en verre noir.
    case base
}

/// Un style complet : palette, typographie, matériaux, fond et mise en page.
/// Les écrans lisent `@Environment(\.theme)`, jamais une couleur en dur ; services et modèles l'ignorent.
struct Theme: Identifiable, Sendable {
    let id: String
    let name: String
    let summary: String
    let colorScheme: ColorScheme
    let colors: ThemeColors
    var typography = ThemeTypography.base
    var materials: ThemeMaterials
    var backdrop: ThemeBackdropStyle
    var layout: ThemeLayout
    var shape = ThemeShape()
    var space = ThemeSpacing()
    let knobShadow: ThemeShadow

    /// Styles proposés dans les Réglages. Maison claire en est sortie le 8 décembre : un choix
    /// enregistré « maison-claire » retombe sur la base.
    static let all: [Theme] = [.base]

    static func resolve(_ id: String) -> Theme {
        all.first { $0.id == id } ?? .base
    }

    /// Thème choisi, avec le repli en aplat appliqué s'il est demandé.
    static func resolve(_ style: StyleSettings) -> Theme {
        resolve(style.themeId).flattened(style.flatGlass)
    }

    func flattened(_ flat: Bool) -> Theme {
        var copy = self
        copy.materials.usesBlur = !flat
        return copy
    }

    /// « Verre noir » : liquid glass sur fond noir texturé, palette neutre. La couleur vient des données
    /// (lampes, pochettes), pas d'accent de marque. L'identifiant reste « maison » pour les réglages déjà enregistrés.
    static let base = Theme(
        id: "maison",
        name: "Verre noir",
        summary: "Cartes en verre dépoli sur fond noir. La couleur vient des lampes et des pochettes.",
        colorScheme: .dark,
        colors: ThemeColors(
            background: Color(hex: 0x000000),
            surface: Color.white.opacity(0.08),
            surface2: Color.white.opacity(0.12),
            surface3: Color.white.opacity(0.20),
            elevated: Color(hex: 0x1C1C1E),
            text: Color(hex: 0xFFFFFF),
            textMuted: Color(hex: 0xA1A1A8),
            border: Color.white.opacity(0.14),
            primary: Color(hex: 0xFFFFFF),
            primaryText: Color(hex: 0x000000),
            accent: Color(hex: 0xFFFFFF),
            positive: Color(hex: 0x30D158),
            warning: Color(hex: 0xFF9F0A),
            danger: Color(hex: 0xFF453A),
            track: Color.white.opacity(0.18),
            tileOn: Color.white.opacity(0.14),
            tileOff: Color.white.opacity(0.05),
            tileOffIcon: Color.white.opacity(0.12),
            tileOffText: Color(hex: 0xA1A1A8),
            knob: Color(hex: 0xFFFFFF),
            inkDark: Color(hex: 0x1C1C1E),
            inkLight: Color(hex: 0xFFFFFF)
        ),
        materials: .verreNoir,
        backdrop: .darkTexture,
        layout: .base,
        knobShadow: ThemeShadow(color: .black.opacity(0.5), radius: 2, y: 1)
    )
}

extension EnvironmentValues {
    @Entry var theme: Theme = .base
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
