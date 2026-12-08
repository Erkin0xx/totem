import SwiftUI

struct RootView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let router = services.router
        let hidesPages = GuestRules.hidesPages(screen: router.screen, isGuestActive: services.modes.isActive(.guest),
                                               isRestoring: router.isRestoringGuest)
        ZStack {
            ThemeBackdrop()
            if !hidesPages {
                PagerView()
            }
        }
        .overlay(alignment: .top) {
            if !hidesPages {
                ShellBanners()
                    .padding(.top, 12)
            }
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
        .debugLaunchRoute()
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
            .accessibilityLabel("Écran éteint. Toucher pour rallumer.")
    }
}

/// Aiguille un écran dédié vers sa vue.
private struct ScreenHost: View {
    let screen: Screen

    var body: some View {
        ZStack {
            ThemeBackdrop()
            ThemedScreen(screen: screen)
        }
        .statusBarHidden()
    }
}
