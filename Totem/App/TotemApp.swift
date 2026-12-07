import SwiftUI

@main
struct TotemApp: App {
    @State private var services = AppServices(environment: .live())
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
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
}
