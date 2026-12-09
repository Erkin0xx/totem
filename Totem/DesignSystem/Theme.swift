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
    /// Texte secondaire : unités, date, artiste, minimum de température.
    var textMuted: Color
    /// Texte tertiaire, seulement sur carte ou sur fond : heures de l'arc solaire, lampe éteinte, « Démo ».
    var textTertiary: Color
    var border: Color
    /// Filets de liste.
    var separator: Color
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

/// Rayons, tous en `style: .continuous`. Les boutons sont des capsules.
struct ThemeShape: Sendable {
    var cardRadius: CGFloat = 28
    /// Pastille d'en-tête de 64 pt de haut.
    var pillRadius: CGFloat = 22
    /// Tuile de lampe, pochette, encart dans une carte.
    var controlRadius: CGFloat = 16
}

/// Échelle de base 4 : 4, 8, 12, 16, 20, 24, 32, 40, rien d'autre.
struct ThemeSpacing: Sendable {
    /// Marge d'écran sans barre de navigation (pages actuelles, écrans plein écran).
    var screen: CGFloat = 28
    /// Marge d'écran quand la barre de navigation verticale est là.
    var screenWithRail: CGFloat = 20
    var column: CGFloat = 20
    /// Entre deux cartes et entre deux rangées.
    var gutter: CGFloat = 16
    /// Entre deux sections d'un écran.
    var section: CGFloat = 24
    /// Entre éléments d'une carte.
    var grid: CGFloat = 12
    /// Entre deux groupes d'une même carte.
    var group: CGFloat = 16
    /// Entre un picto et sa valeur.
    var iconGap: CGFloat = 8
    var cardPadding: CGFloat = 20
    /// Demi-carte et pastille.
    var cardPaddingCompact: CGFloat = 16
    /// Cible tactile par défaut, lisible et touchable à 2 m (CDC : 60 pt).
    var minTouch: CGFloat = 60
    /// Plancher absolu, pour les petits éléments listés (pastilles de couleur, lignes de liste).
    var minTouchFloor: CGFloat = 44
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

    /// Thème unique depuis le 8 décembre : un choix enregistré « maison-claire » retombe sur la base. Les
    /// Réglages (Écran et style) ne proposent plus que le verre.
    static let all: [Theme] = [.base]

    static func resolve(_ id: String) -> Theme {
        all.first { $0.id == id } ?? .base
    }

    /// Thème choisi, avec le repli en aplat appliqué s'il est demandé ou si l'appareil le réclame
    /// (« Réduire la transparence », économie d'énergie, surchauffe) en mode Automatique.
    static func resolve(_ style: StyleSettings, device: GlassDeviceState = .nominal) -> Theme {
        resolve(style.themeId).flattened(!GlassRules.usesBlur(style.glass, device: device))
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
            textMuted: Color(hex: 0xADADB3),
            textTertiary: Color(hex: 0x8E8E94),
            border: Color.white.opacity(0.14),
            separator: Color.white.opacity(0.08),
            primary: Color(hex: 0xFFFFFF),
            primaryText: Color(hex: 0x000000),
            accent: Color(hex: 0xFFFFFF),
            positive: Color(hex: 0x30D158),
            warning: Color(hex: 0xFF9F0A),
            danger: Color(hex: 0xFF6961),
            track: Color.white.opacity(0.14),
            tileOn: Color.white.opacity(0.14),
            tileOff: Color.white.opacity(0.04),
            tileOffIcon: Color.white.opacity(0.10),
            tileOffText: Color(hex: 0xADADB3),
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
