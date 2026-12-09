import SwiftUI

/// Force du flou d'arrière-plan d'un panneau.
enum GlassIntensity: String, Sendable {
    case ultraThin, thin, regular

    var material: Material {
        switch self {
        case .ultraThin: .ultraThinMaterial
        case .thin: .thinMaterial
        case .regular: .regularMaterial
        }
    }
}

/// Matériaux d'un thème : verre des panneaux, aplats des contrôles, liseré et ombre.
struct ThemeMaterials: Sendable {
    /// Coupé par le repli « aplat translucide » des Réglages.
    var usesBlur: Bool
    var intensity: GlassIntensity
    /// Voile posé sur le flou ; c'est lui qui donne la teinte du verre.
    var panelTint: Color
    /// Panneau sans flou (repli) : aplat translucide sur la texture.
    var panelFlat: Color
    /// Panneau dans un panneau : jamais de verre dans du verre.
    var panelNested: Color
    var control: Color
    var controlPressed: Color
    /// Voile d'une carte ou d'une pastille cliquable pressée, posé au-dessus du verre.
    var pressedVeil: Color
    /// Liseré : un seul trait qui fait bordure et reflet du haut, de `highlight` en haut à `borderBottom` en bas.
    var highlight: Color
    var border: Color
    var borderBottom: Color
    var shadow: ThemeShadow
    /// Rayon du halo des pastilles de couleur (lampes allumées).
    var haloRadius: CGFloat

    /// Valeurs de la spécification « liquid glass noir ». Cible : une carte mesurée sur capture tombe entre
    /// `#18181B` et `#242427`, en dépoli comme en aplat ; si elle en sort, seule l'opacité du voile se règle.
    static let verreNoir = ThemeMaterials(
        usesBlur: true,
        intensity: .ultraThin,
        panelTint: Color(hex: 0x0E0E10).opacity(0.30),
        panelFlat: Color(hex: 0x1C1C1F).opacity(0.86),
        panelNested: Color.white.opacity(0.04),
        control: Color.white.opacity(0.10),
        controlPressed: Color.white.opacity(0.18),
        pressedVeil: Color.white.opacity(0.08),
        highlight: Color.white.opacity(0.24),
        border: Color.white.opacity(0.10),
        borderBottom: Color.white.opacity(0.07),
        shadow: ThemeShadow(color: .black.opacity(0.40), radius: 24, y: 12),
        haloRadius: 8
    )
}

/// Rôle d'une surface en verre.
enum GlassRole: Sendable {
    /// Grande carte : seul élément qui porte un vrai `Material`.
    case panel
    /// Bouton, pastille : toujours un aplat translucide, pour ne jamais empiler de flou.
    case control
}

extension EnvironmentValues {
    /// Vrai sous un panneau en verre : les panneaux imbriqués deviennent des aplats.
    @Entry var isInsideGlass = false
    /// Vrai dans un contenu qui défile : les panneaux y deviennent des aplats (`GlassRules.panelBlurs`).
    @Entry var flattensGlass = false
}

/// Défilement vertical dont les cartes sont en aplat, sans flou ni ombre. Sa dernière ligne remonte au-dessus de
/// la poignée du dock (`DockMetrics.handleClearance`).
struct FlatGlassScrollView<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.vertical) { content }
            .contentMargins(.bottom, DockMetrics.handleClearance, for: .scrollContent)
            .environment(\.flattensGlass, true)
    }
}

extension View {
    /// Fond en verre du thème actif. Sur l'A10, un seul `Material` par carte et jamais de verre dans du verre :
    /// seuls les panneaux de premier niveau floutent, tout le reste est un aplat translucide.
    func glass<S: InsettableShape>(_ shape: S, role: GlassRole = .panel, fill: Color? = nil, isPressed: Bool = false) -> some View {
        modifier(GlassBackground(shape: shape, role: role, fill: fill, isPressed: isPressed))
    }

    /// Halo lumineux autour d'une couleur de données (lampe allumée).
    func halo(_ color: Color, isOn: Bool = true) -> some View {
        modifier(Halo(color: color, isOn: isOn))
    }
}

private struct GlassBackground<S: InsettableShape>: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.isInsideGlass) private var isInsideGlass
    @Environment(\.flattensGlass) private var flattensGlass
    let shape: S
    let role: GlassRole
    let fill: Color?
    let isPressed: Bool

    func body(content: Content) -> some View {
        let materials = theme.materials
        let isTopPanel = role == .panel && !isInsideGlass
        content
            .environment(\.isInsideGlass, isInsideGlass || role == .panel)
            .background {
                if isTopPanel {
                    panel(materials)
                        .overlay { if isPressed { shape.fill(materials.pressedVeil) } }
                } else {
                    shape.fill(isPressed ? materials.controlPressed : (fill ?? flatFill(materials)))
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: materials.highlight, location: 0),
                            .init(color: materials.border, location: 0.35),
                            .init(color: materials.borderBottom, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
            }
    }

    private func flatFill(_ materials: ThemeMaterials) -> Color {
        role == .panel ? materials.panelNested : materials.control
    }

    /// L'ombre est portée par la forme seule (pas par le contenu), et coupée avec le flou dans le repli.
    @ViewBuilder
    private func panel(_ materials: ThemeMaterials) -> some View {
        if GlassRules.panelBlurs(themeBlurs: materials.usesBlur, isScrolling: flattensGlass) {
            ZStack {
                shape.fill(materials.intensity.material)
                shape.fill(fill ?? materials.panelTint)
            }
            .shadow(color: materials.shadow.color, radius: materials.shadow.radius, y: materials.shadow.y)
        } else {
            shape.fill(fill ?? materials.panelFlat)
        }
    }
}

private struct Halo: ViewModifier {
    @Environment(\.theme) private var theme
    let color: Color
    let isOn: Bool

    func body(content: Content) -> some View {
        content.shadow(color: isOn ? color.opacity(0.6) : .clear, radius: isOn ? theme.materials.haloRadius : 0)
    }
}

/// Pression d'une carte ou d'une pastille en verre : un voile blanc instantané, sans échelle ni animation,
/// puisque rien ne doit bouger dans le verre sur l'A10.
struct GlassPressStyle<S: InsettableShape>: ButtonStyle {
    @Environment(\.theme) private var theme
    let shape: S

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                if configuration.isPressed {
                    shape.fill(theme.materials.pressedVeil).allowsHitTesting(false)
                }
            }
            .contentShape(shape)
    }
}
