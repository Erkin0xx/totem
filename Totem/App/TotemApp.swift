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

/// Racine de la scène de l'iPad. Une vue plutôt que le corps de l'app : le thème y est suivi par Observation,
/// avec l'état de l'appareil (`ThemeHost`) pour le repli automatique en aplat.
private struct MainSceneRoot: View {
    let services: AppServices
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ThemeHost {
            RootView()
        }
        .environment(services)
        .task { await services.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await services.didBecomeActive() }
            }
        }
    }
}
