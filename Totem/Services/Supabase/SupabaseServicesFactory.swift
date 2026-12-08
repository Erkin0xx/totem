import Foundation

@MainActor
enum SupabaseServicesFactory {
    static let isLiveAvailable = true

    /// En Réel, un seul client Supabase (`SupabaseBackend`) est partagé par tous les services.
    /// Projet non configuré : les services Live tournent à vide avec `health = .notConfigured`.
    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> SupabaseServices {
        switch mode {
        case .live:
            let backend = SupabaseBackend(settings: settings.value.supabase, clock: environment.clock)
            if backend == nil { Log.supabase.info("Supabase non configuré : services Réel à vide") }
            return SupabaseServices(
                auth: LiveSupabaseAuthService(backend: backend),
                recipes: LiveRecipesService(backend: backend, clock: environment.clock),
                messages: LiveMessagesService(backend: backend, clock: environment.clock),
                commands: LiveCommandsService(backend: backend, clock: environment.clock),
                presence: LivePresenceService(backend: backend),
                reports: LiveReportsSupabaseService(backend: backend, time: environment.time),
                wakeAlarms: LiveWakeAlarmsService(backend: backend, time: environment.time)
            )
        case .demo:
            return SupabaseServices(
                auth: DemoSupabaseAuthService(),
                recipes: DemoRecipesService(clock: environment.clock),
                messages: DemoMessagesService(clock: environment.clock),
                commands: DemoCommandsService(clock: environment.clock),
                presence: DemoPresenceService(clock: environment.clock),
                reports: DemoReportsSupabaseService(clock: environment.clock, time: environment.time),
                wakeAlarms: DemoWakeAlarmsService(time: environment.time)
            )
        }
    }
}
