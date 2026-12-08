import SwiftUI

extension Page {
    /// Picto de la page dans la barre de navigation.
    var systemImage: String {
        switch self {
        case .home: "house.fill"
        case .plan: "map.fill"
        case .music: "music.note"
        case .recipes: "fork.knife"
        case .weather: "cloud.sun.fill"
        case .sport: "sportscourt.fill"
        case .trips: "tram.fill"
        case .life: "checklist"
        }
    }
}

/// Barre de navigation verticale en verre, à gauche de chaque page : un picto par page, la page affichée en blanc
/// plein, puis les modes, le QR du Wi-Fi et les Réglages. Un seul flou pour toute la barre : les boutons sont
/// des pictos sans fond. Elle s'ajoute au balayage horizontal, qui reste.
struct NavigationRail: View {
    /// Largeur de la barre (spécification 5.8), posée à `theme.space.screenWithRail` du bord.
    static let width: CGFloat = 76
    /// Écart entre la barre et le contenu des pages.
    static let contentGap: CGFloat = 24
    /// Hauteur de la zone tactile de chaque bouton : 8 pages et 3 boutons tiennent dans 728 pt, ronds de 56
    /// espacés de 8 comme dans la spécification, mais la zone couvre l'écart pour atteindre 60 pt.
    static let slotHeight: CGFloat = 64
    static let buttonDiameter: CGFloat = 56

    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let current: Page
    let select: (Page) -> Void
    let showWifi: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Page.allCases) { page in
                Button { select(page) } label: {
                    Image(systemName: page.systemImage)
                }
                .buttonStyle(RailButtonStyle(isSelected: page == current))
                .accessibilityLabel(page.title)
                .accessibilityAddTraits(page == current ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Rectangle()
                .fill(theme.colors.separator)
                .frame(width: 40, height: 1)
                .padding(.vertical, 6)
                .accessibilityHidden(true)
            modesMenu
            Button(action: showWifi) {
                Image(systemName: "qrcode")
            }
            .buttonStyle(RailButtonStyle(isSelected: false))
            .accessibilityLabel("QR code du Wi-Fi")
            Button { services.router.present(.settings) } label: {
                Image(systemName: "gearshape.fill")
            }
            .buttonStyle(RailButtonStyle(isSelected: false))
            .accessibilityLabel("Réglages")
        }
        .padding(.vertical, 10)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .glass(Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Navigation")
    }

    private var modesMenu: some View {
        Menu {
            Button("Bonne nuit", systemImage: "moon.zzz") { activate(.goodNight) }
            Button("Cheminée", systemImage: "flame") { services.router.present(.fireplace) }
            if services.environment.secrets.string(for: .guestExitCode) != nil {
                Button("Mode Invité", systemImage: "person.2") { activate(.guest) }
            } else {
                Button("Mode Invité : régler d'abord le code", systemImage: "person.2") {
                    services.router.present(.settings)
                }
            }
        } label: {
            RailIcon(systemImage: "moon.fill", isSelected: false, isPressed: false)
        }
        .accessibilityLabel("Modes : Bonne nuit, Cheminée, Invité")
    }

    private func activate(_ mode: HouseMode) {
        Task {
            do {
                try await services.house.activateMode(mode)
            } catch {
                Log.app.error("Mode \(mode.rawValue, privacy: .public) refusé : \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

/// Bouton de la barre : page affichée en blanc plein et picto noir, les autres en picto blanc sans fond.
/// La pression pose un voile blanc instantané, sans échelle ni animation.
private struct RailButtonStyle: ButtonStyle {
    var isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .modifier(RailIconFrame(isSelected: isSelected, isPressed: configuration.isPressed))
    }
}

private struct RailIcon: View {
    let systemImage: String
    let isSelected: Bool
    let isPressed: Bool

    var body: some View {
        Image(systemName: systemImage)
            .modifier(RailIconFrame(isSelected: isSelected, isPressed: isPressed))
    }
}

private struct RailIconFrame: ViewModifier {
    @Environment(\.theme) private var theme
    let isSelected: Bool
    let isPressed: Bool

    func body(content: Content) -> some View {
        content
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(isSelected ? theme.colors.primaryText : theme.colors.text)
            .frame(width: NavigationRail.buttonDiameter, height: NavigationRail.buttonDiameter)
            .background {
                if isSelected {
                    Circle().fill(PrimaryButtonStyle.fill(theme: theme, isPressed: isPressed, isEnabled: true))
                } else if isPressed {
                    Circle().fill(theme.materials.pressedVeil)
                }
            }
            .frame(width: NavigationRail.width, height: NavigationRail.slotHeight)
            .contentShape(Rectangle())
    }
}

extension View {
    /// Marges d'une page posée à droite de la barre de navigation.
    func pageInsets(_ theme: Theme) -> some View {
        padding(.leading, NavigationRail.contentGap)
            .padding(.trailing, theme.space.screenWithRail)
            .padding(.vertical, theme.space.screenWithRail)
    }
}
