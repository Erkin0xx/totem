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
        return ServiceEnvironment(
            clock: SystemClock(),
            time: .paris,
            secrets: KeychainStore(),
            store: FileLocalStore.applicationSupport(),
            http: URLSessionTransport(),
            defaultMode: defaultMode
        )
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
