import SwiftUI

struct RootView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let router = services.router
        ZStack {
            theme.colors.background.ignoresSafeArea()
            PagerView()
        }
        .overlay(alignment: .top) {
            ShellBanners()
                .padding(.top, 12)
        }
        .overlay {
            if router.isBlackout {
                BlackoutView()
            }
        }
        .simultaneousGesture(TapGesture().onEnded {
            router.noteInteraction(at: services.environment.clock.now)
        })
        .fullScreenCover(item: Binding(
            get: { router.screen },
            set: { if $0 == nil { router.dismiss() } }
        )) { screen in
            ScreenHost(screen: screen)
                .environment(services)
                .environment(\.theme, theme)
                .preferredColorScheme(theme.colorScheme)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}

/// Écran noir quand la maison est vide. Un toucher le lève.
private struct BlackoutView: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        Color.black
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { services.router.isBlackout = false }
            .accessibilityLabel("Écran en veille. Toucher pour rallumer.")
    }
}

/// Aiguille un écran dédié vers sa vue.
private struct ScreenHost: View {
    @Environment(\.theme) private var theme
    let screen: Screen

    var body: some View {
        ZStack {
            theme.colors.background.ignoresSafeArea()
            switch screen {
            case .settings: SettingsView()
            case .standby: StandbyView()
            case .goodNight: GoodNightView()
            case .guest: GuestView()
            case .cooking(let id): CookingView(recipeId: id)
            case .wifiQR: WifiQRView()
            case .energy: EnergyDetailView()
            case .fireplace: FireplaceView()
            }
        }
        .statusBarHidden()
    }
}
