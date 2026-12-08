import SwiftUI

@main
struct TotemApp: App {
    @State private var services = AppServices(environment: .live())
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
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
}
