import Foundation

/// Dépendances communes passées aux fabriques de services.
struct ServiceEnvironment: Sendable {
    var clock: any AppClock
    var time: TimeContext
    var secrets: any SecretStore
    var store: any LocalStore
    var http: any HTTPTransport
    /// Mode d'un domaine que l'utilisateur n'a pas réglé : démo dans le simulateur, réel sur l'iPad.
    var defaultMode: ServiceMode

    static func live() -> ServiceEnvironment {
        #if targetEnvironment(simulator)
        let defaultMode = ServiceMode.demo
        #else
        let defaultMode = ServiceMode.live
        #endif
        #if DEBUG
        let secrets = DebugSecretOverlay.wrap(KeychainStore())
        #else
        let secrets: any SecretStore = KeychainStore()
        #endif
        return ServiceEnvironment(
            clock: SystemClock(),
            time: launchTime(),
            secrets: secrets,
            store: FileLocalStore.applicationSupport(),
            http: URLSessionTransport(),
            defaultMode: defaultMode
        )
    }

    /// Paris ; en Debug, `-TotemTimeZone America/Los_Angeles` change l'heure murale, pour capturer de jour
    /// comme de nuit dans le simulateur sans toucher à l'horloge du Mac. À défaut, `-TotemMoment evening` place
    /// l'heure murale à une heure réaliste du moment (`DemoWallClock`). Sans effet en Release.
    private static func launchTime() -> TimeContext {
        #if DEBUG
        if let identifier = UserDefaults.standard.string(forKey: "TotemTimeZone"),
           let zone = TimeZone(identifier: identifier) {
            return TimeContext(timeZone: zone)
        }
        if let period = UserDefaults.standard.string(forKey: "TotemMoment").flatMap(DayPeriod.init(rawValue:)),
           let zone = DemoWallClock.timeZone(for: period, at: Date()) {
            return TimeContext(timeZone: zone)
        }
        #endif
        return .paris
    }

    static func preview() -> ServiceEnvironment {
        ServiceEnvironment(
            clock: SystemClock(),
            time: .paris,
            secrets: InMemorySecretStore(),
            store: InMemoryLocalStore(),
            http: URLSessionTransport(),
            defaultMode: .demo
        )
    }
}
