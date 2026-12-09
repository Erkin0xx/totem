import Foundation

/// Exécute les commandes de Claude, une à la fois, uniquement via `HouseActions`.
///
/// Chaque id n'est exécuté qu'une fois : une commande revue au réabonnement ou à la
/// resynchronisation n'est pas rejouée. Si l'écriture du statut échoue (réseau), le résultat
/// est gardé et renvoyé à la prochaine apparition de la commande, sans nouvelle exécution.
///
/// Risque accepté : `handled` et les statuts non écrits vivent en mémoire. Si Totem est relancé
/// entre l'action et l'écriture du statut, la commande, restée `pending`, est rejouée au
/// redémarrage, tant qu'elle a moins de 11 minutes. Les actions de la liste blanche
/// (allumer, éteindre, scène, musique, mode) supportent ce double passage.
@MainActor
final class CommandRunner {
    private let commands: any CommandsService
    private let house: any HouseActions
    private let clock: any AppClock
    private var task: Task<Void, Never>?
    private var handled: Set<RemoteCommand.ID> = []
    private var unsentCompletions: [RemoteCommand.ID: CommandCompletion] = [:]

    init(commands: any CommandsService, house: any HouseActions, clock: any AppClock) {
        self.commands = commands
        self.house = house
        self.clock = clock
    }

    func start() {
        guard task == nil else { return }
        let stream = commands.pendingCommands()
        task = Task { [weak self] in
            for await command in stream {
                guard !Task.isCancelled else { return }
                await self?.handle(command)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    func handle(_ command: RemoteCommand) async {
        guard command.status == .pending else { return }
        if let completion = unsentCompletions[command.id] {
            await send(completion, for: command.id)
            return
        }
        // Demande de Totem à Claude (lot Partage) : c'est Claude qui la termine, pas la maison.
        // Restée 30 jours sans réponse, elle est expirée pour ne pas traîner parmi les commandes en attente.
        if ClaudeRequest.isAddressedToClaude(command) {
            guard clock.now.timeIntervalSince(command.createdAt) > ClaudeRequest.maxPendingAge,
                  handled.insert(command.id).inserted else { return }
            Log.commands.notice("Demande à Claude expirée \(command.action, privacy: .public)")
            await send(CommandCompletion(status: .expired, result: "Demande restée sans réponse pendant 30 jours."), for: command.id)
            return
        }
        guard handled.insert(command.id).inserted else { return }

        let completion: CommandCompletion
        switch CommandRules.evaluate(command, now: clock.now) {
        case .reject(let reason):
            Log.commands.notice("Commande refusée \(command.action, privacy: .public) : \(reason, privacy: .public)")
            completion = CommandCompletion(status: .rejected, result: reason)
        case .expire(let reason):
            Log.commands.notice("Commande expirée \(command.action, privacy: .public), créée à \(command.createdAt, privacy: .public)")
            completion = CommandCompletion(status: .expired, result: reason)
        case .execute(let parsed):
            do {
                try await perform(parsed)
                Log.commands.info("Commande exécutée \(command.action, privacy: .public)")
                completion = CommandCompletion(status: .done, result: parsed.successMessage)
            } catch {
                Log.commands.error("Commande en échec \(command.action, privacy: .public) : \(error.localizedDescription, privacy: .public)")
                completion = CommandCompletion(status: .failed, result: error.localizedDescription)
            }
        }
        await send(completion, for: command.id)
    }

    private func perform(_ command: ParsedCommand) async throws {
        switch command {
        case .activateScene(let scene, let room): try await house.activateScene(named: scene, room: room)
        case .setRoom(let room, let on, let brightness): try await house.setRoom(named: room, on: on, brightness: brightness)
        case .allOff: try await house.allOff()
        case .music(let action): try await house.music(action)
        case .activateMode(let mode): try await house.activateMode(mode)
        }
    }

    private func send(_ completion: CommandCompletion, for id: RemoteCommand.ID) async {
        do {
            try await commands.complete(id, status: completion.status, result: completion.result)
            unsentCompletions.removeValue(forKey: id)
        } catch {
            unsentCompletions[id] = completion
            Log.commands.error("Statut de commande non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }
}
