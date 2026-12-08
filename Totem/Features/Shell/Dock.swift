import SwiftUI

extension Page {
    /// Picto de la page dans le dock.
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

/// Dock en verre centré en bas de l'écran, à la manière de celui d'iPadOS (décision 028) : un picto par page,
/// la page affichée en blanc plein, un filet, puis les modes, le QR du Wi-Fi et les Réglages. Un seul flou pour
/// tout le dock, les boutons sont des pictos sans fond. Il se pose par-dessus les pages quand il est montré.
struct Dock: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let current: Page
    let select: (Page) -> Void
    let showWifi: () -> Void
    /// Doigt posé ou levé sur un bouton.
    let onPress: (Bool) -> Void
    let onMenu: () -> Void

    static var buttonCount: Int { Page.allCases.count + 3 }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Page.allCases) { page in
                Button { select(page) } label: {
                    Image(systemName: page.systemImage)
                }
                .buttonStyle(DockButtonStyle(isSelected: page == current, onPress: onPress))
                .accessibilityLabel(page.title)
                .accessibilityAddTraits(page == current ? .isSelected : [])
            }
            Rectangle()
                .fill(theme.colors.separator)
                .frame(width: DockMetrics.separatorWidth, height: 40)
                .padding(.horizontal, DockMetrics.separatorGap)
                .accessibilityHidden(true)
            modesMenu
            Button(action: showWifi) {
                Image(systemName: "qrcode")
            }
            .buttonStyle(DockButtonStyle(isSelected: false, onPress: onPress))
            .accessibilityLabel("QR code du Wi-Fi")
            Button { services.router.present(.settings) } label: {
                Image(systemName: "gearshape.fill")
            }
            .buttonStyle(DockButtonStyle(isSelected: false, onPress: onPress))
            .accessibilityLabel("Réglages")
        }
        .padding(.horizontal, DockMetrics.horizontalPadding)
        .frame(height: DockMetrics.height)
        .glass(Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Dock")
    }

    private var modesMenu: some View {
        Menu {
            Button("Bonne nuit", systemImage: "moon.zzz") { activate(.goodNight) }
            Button("Cheminée", systemImage: "flame") { services.router.present(.fireplace) }
            Button("Invité", systemImage: "person.2") {
                Task { await GuestModeHandler.activateOrAskForCode(services) }
            }
            Divider()
            Button("Réveils de demain", systemImage: "alarm") { services.router.present(.wakeAlarms) }
        } label: {
            Image(systemName: "moon.fill")
        }
        .menuStyle(.button)
        .buttonStyle(DockButtonStyle(isSelected: false) { isPressed in
            onPress(isPressed)
            if !isPressed { onMenu() }
        })
        .accessibilityLabel("Modes : Bonne nuit, Cheminée, Invité, et réveils de demain")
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

/// Bouton du dock : page affichée en blanc plein et picto noir, les autres en picto blanc sans fond. La pression
/// pose un voile blanc instantané, sans échelle ni animation, et retient le dock tant que le doigt est posé.
private struct DockButtonStyle: ButtonStyle {
    var isSelected: Bool
    var onPress: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        DockButtonLabel(label: configuration.label, isSelected: isSelected, isPressed: configuration.isPressed,
                        onPress: onPress)
    }
}

private struct DockButtonLabel<Label: View>: View {
    @Environment(\.theme) private var theme
    let label: Label
    let isSelected: Bool
    let isPressed: Bool
    let onPress: (Bool) -> Void

    var body: some View {
        label
            .labelStyle(.iconOnly)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(isSelected ? theme.colors.primaryText : theme.colors.text)
            .frame(width: DockMetrics.buttonDiameter, height: DockMetrics.buttonDiameter)
            .background {
                if isSelected {
                    Circle().fill(PrimaryButtonStyle.fill(theme: theme, isPressed: isPressed, isEnabled: true))
                } else if isPressed {
                    Circle().fill(theme.materials.pressedVeil)
                }
            }
            .frame(width: DockMetrics.slotWidth, height: DockMetrics.height)
            .contentShape(Rectangle())
            .onChange(of: isPressed) { _, pressed in onPress(pressed) }
            .onDisappear { if isPressed { onPress(false) } }
    }
}

/// Poignée du dock caché : un trait discret au bas de l'écran ; un toucher montre le dock.
struct DockHandle: View {
    @Environment(\.theme) private var theme
    let reveal: () -> Void

    var body: some View {
        Button(action: reveal) {
            Capsule()
                .fill(theme.colors.textTertiary.opacity(0.7))
                .frame(width: DockMetrics.handleSize.width, height: DockMetrics.handleSize.height)
                .padding(.bottom, DockMetrics.handleBottom)
                .frame(width: DockMetrics.handleTouchSize.width, height: DockMetrics.handleTouchSize.height,
                       alignment: .bottom)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Afficher le Dock")
    }
}

/// Dock et poignée posés en bas, par-dessus les pages. Le dock caché reste dans la hiérarchie, sous le bord de
/// l'écran : un menu lune ouvert garde son ancrage.
///
/// Verre : le dock passe en aplat tant qu'il glisse, qu'il est caché ou que les pages défilent sous lui, et
/// retrouve son flou une fois posé. Rien ne s'anime sur du verre au repos.
struct DockOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let dock: DockController
    let current: Page
    let pagesAreMoving: Bool
    let select: (Page) -> Void
    let showWifi: () -> Void
    /// Valeur de `isRevealed` une fois le glissement terminé ; différente pendant qu'il glisse.
    @State private var settled: Bool?

    var body: some View {
        let isRevealed = dock.isRevealed
        let isSliding = settled != isRevealed
        ZStack(alignment: .bottom) {
            if dock.isAllowed {
                DockHandle { dock.revealFromHandle() }
                    .animation(.easeOut(duration: 0.2)) { $0.opacity(isRevealed ? 0 : 1) }
                    .allowsHitTesting(!isRevealed)
                    .accessibilityHidden(isRevealed)
            }
            Dock(current: current, select: select, showWifi: showWifi,
                 onPress: { dock.setTouching($0) }, onMenu: { dock.noteMenuOpened() })
                .environment(\.flattensGlass, !isRevealed || isSliding || pagesAreMoving)
                .animation(dockAnimation(revealing: isRevealed)) { content in
                    content
                        .offset(y: isRevealed || reduceMotion ? 0 : DockMetrics.hiddenOffset)
                        .opacity(isRevealed ? 1 : 0)
                }
                .padding(.bottom, DockMetrics.bottomGap)
                .allowsHitTesting(isRevealed)
                .accessibilityHidden(!isRevealed)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .task(id: isRevealed) {
            let duration = reduceMotion ? 0.2 : PageMotion.baseDuration
            guard (try? await Task.sleep(for: .seconds(duration + 0.05))) != nil else { return }
            settled = isRevealed
        }
    }

    private func dockAnimation(revealing: Bool) -> Animation {
        if reduceMotion { return .easeOut(duration: 0.2) }
        return revealing ? .smooth(duration: PageMotion.baseDuration) : .smooth(duration: 0.3)
    }
}

extension View {
    /// Marges d'une page : 20 pt de chaque côté, toute la largeur de l'écran. Le dock se pose par-dessus quand
    /// il est montré ; caché, sa poignée tient dans la marge du bas (décision 028).
    func pageInsets(_ theme: Theme) -> some View {
        padding(theme.space.pageMargin)
    }
}
