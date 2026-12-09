import Foundation

/// Un mode de la maison (cinéma, Bonne nuit, Invité), implémenté par le lot qui le possède.
@MainActor
protocol HouseModeHandler: AnyObject {
    var mode: HouseMode { get }
    func activate() async throws
    func deactivate() async throws
    /// Le mode est terminé par un autre (`HouseMode.abandons`) : oublier son état sans rien rejouer.
    func abandon()
}

extension HouseModeHandler {
    func abandon() {}
}

@MainActor
@Observable
final class ModeController {
    private(set) var activeModes: Set<HouseMode> = []
    @ObservationIgnored private var handlers: [HouseMode: any HouseModeHandler] = [:]
    /// Appelé avant qu'un mode prenne les lampes : la cheminée s'y éteint d'abord, pour qu'aucun mode
    /// ne photographie ni ne restaure ses flammes.
    @ObservationIgnored var willActivate: (@MainActor (HouseMode) async -> Void)?

    init() {}

    func register(_ handler: any HouseModeHandler) {
        handlers[handler.mode] = handler
    }

    func handler(for mode: HouseMode) -> (any HouseModeHandler)? {
        handlers[mode]
    }

    func isActive(_ mode: HouseMode) -> Bool {
        activeModes.contains(mode)
    }

    func activate(_ mode: HouseMode) async throws {
        guard let handler = handlers[mode] else { throw HouseActionError.modeUnavailable(mode) }
        await willActivate?(mode)
        try await handler.activate()
        for ended in mode.abandons where activeModes.contains(ended) {
            handlers[ended]?.abandon()
            activeModes.remove(ended)
            Log.app.info("Mode \(ended.rawValue, privacy: .public) terminé par \(mode.rawValue, privacy: .public)")
        }
        activeModes.insert(mode)
        Log.app.info("Mode activé : \(mode.rawValue, privacy: .public)")
    }

    func deactivate(_ mode: HouseMode) async throws {
        guard let handler = handlers[mode] else { throw HouseActionError.modeUnavailable(mode) }
        guard activeModes.contains(mode) else { return }
        // Une sortie qui échoue en partie termine quand même le mode : sinon on resterait bloqué dedans.
        defer {
            activeModes.remove(mode)
            Log.app.info("Mode désactivé : \(mode.rawValue, privacy: .public)")
        }
        try await handler.deactivate()
    }
}
