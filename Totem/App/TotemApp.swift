import SwiftUI

@main
struct TotemApp: App {
    @UIApplicationDelegateAdaptor(TotemAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            MainSceneRoot(services: appDelegate.services)
        }
    }
}

/// Racine de la scène de l'iPad. Une vue plutôt que le corps de l'app : le thème y est suivi par Observation.
private struct MainSceneRoot: View {
    let services: AppServices
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        RootView()
            .environment(services)
            .environment(\.theme, services.theme)
            .preferredColorScheme(services.theme.colorScheme)
            .task { await services.start() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await services.didBecomeActive() }
                }
            }
    }
}
