import Foundation

/// Retrouve le gestionnaire d'un mode depuis sa vue. `ModeController` (socle) garde ses
/// gestionnaires privés ; en attendant un accès par le socle, chaque gestionnaire d'écran
/// s'inscrit ici, par conteneur de services, en référence faible.
@MainActor
enum ModeHandlerRegistry {
    private struct Key: Hashable {
        var services: ObjectIdentifier
        var mode: HouseMode
    }

    private struct WeakHandler {
        weak var handler: (any HouseModeHandler)?
    }

    private static var handlers: [Key: WeakHandler] = [:]

    static func register(_ handler: any HouseModeHandler, services: AppServices) {
        handlers = handlers.filter { $0.value.handler != nil }
        handlers[Key(services: ObjectIdentifier(services), mode: handler.mode)] = WeakHandler(handler: handler)
    }

    static func handler<Handler: HouseModeHandler>(_ type: Handler.Type, mode: HouseMode, services: AppServices) -> Handler? {
        handlers[Key(services: ObjectIdentifier(services), mode: mode)]?.handler as? Handler
    }
}
