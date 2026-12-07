import Foundation

@MainActor
enum SupabaseServicesFactory {
    static let isLiveAvailable = false

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> SupabaseServices {
        SupabaseServices(
            auth: DemoSupabaseAuthService(),
            recipes: DemoRecipesService(clock: environment.clock),
            messages: DemoMessagesService(clock: environment.clock),
            commands: DemoCommandsService(),
            presence: DemoPresenceService(clock: environment.clock)
        )
    }
}
