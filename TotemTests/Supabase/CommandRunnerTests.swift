import Foundation
import Testing
@testable import Totem

@MainActor
final class FakeHouse: HouseActions {
    var calls: [String] = []
    var error: (any Error)?

    func allOff() async throws {
        calls.append("allOff")
        if let error { throw error }
    }

    func activateScene(named name: String, room: String?) async throws {
        calls.append("scene \(name) \(room ?? "-")")
        if let error { throw error }
    }

    func setRoom(named name: String, on: Bool?, brightness: Int?) async throws {
        calls.append("room \(name) \(on.map(String.init) ?? "-") \(brightness.map(String.init) ?? "-")")
        if let error { throw error }
    }

    func music(_ action: MusicAction) async {
        calls.append("music \(action.rawValue)")
    }

    func activateMode(_ mode: HouseMode) async throws {
        calls.append("mode \(mode.rawValue)")
        if let error { throw error }
    }

    func deactivateMode(_ mode: HouseMode) async throws {}
}

/// Service de commandes dont l'écriture du statut peut échouer.
@MainActor
@Observable
final class FlakyCommandsService: CommandsService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    var recentCommands: [RemoteCommand] = []
    var failWrites = false
    var completions: [(RemoteCommand.ID, CommandStatus, String?)] = []

    func start() async {}
    func stop() {}
    func pendingCommands() -> AsyncStream<RemoteCommand> { AsyncStream { $0.finish() } }

    func complete(_ id: RemoteCommand.ID, status: CommandStatus, result: String?) async throws {
        if failWrites { throw URLError(.notConnectedToInternet) }
        completions.append((id, status, result))
    }
}

@MainActor
struct CommandRunnerTests {
    let clock = TestClock(iso("2026-12-06T21:00:00Z"))

    func command(_ action: String, _ params: [String: JSONValue] = [:], age: TimeInterval = 0) -> RemoteCommand {
        RemoteCommand(id: UUID(), action: action, params: params, status: .pending, result: nil, source: "claude",
                      createdAt: clock.now.addingTimeInterval(-age))
    }

    @Test func executesThroughHouseActionsAndReportsDone() async {
        let commands = DemoCommandsService()
        let house = FakeHouse()
        let runner = CommandRunner(commands: commands, house: house, clock: clock)
        let first = command("scene.activate", ["scene": .string("Cinéma"), "room": .string("Salon")])
        let second = command("room.set", ["room": .string("Cuisine"), "brightness": .number(30)])
        commands.submit(first)
        commands.submit(second)
        await runner.handle(first)
        await runner.handle(second)
        #expect(house.calls == ["scene Cinéma Salon", "room Cuisine - 30"])
        #expect(commands.recentCommands.first { $0.id == first.id }?.status == .done)
        #expect(commands.recentCommands.first { $0.id == first.id }?.result == "Scène Cinéma activée, pièce Salon.")
    }

    @Test func eachIdRunsOnlyOnce() async {
        let commands = DemoCommandsService()
        let house = FakeHouse()
        let runner = CommandRunner(commands: commands, house: house, clock: clock)
        let allOff = command("all.off")
        commands.submit(allOff)
        await runner.handle(allOff)
        await runner.handle(allOff)
        #expect(house.calls == ["allOff"])
    }

    @Test func rejectedExpiredAndFailedCommands() async {
        let commands = DemoCommandsService()
        let house = FakeHouse()
        let runner = CommandRunner(commands: commands, house: house, clock: clock)
        let forbidden = command("door.open")
        let old = command("all.off", age: 12 * 60)
        let unknownRoom = command("room.set", ["room": .string("Garage"), "on": .bool(true)])
        for item in [forbidden, old, unknownRoom] { commands.submit(item) }
        await runner.handle(forbidden)
        await runner.handle(old)
        house.error = HouseActionError.roomNotFound("Garage")
        await runner.handle(unknownRoom)

        func status(_ item: RemoteCommand) -> (CommandStatus?, String?) {
            let found = commands.recentCommands.first { $0.id == item.id }
            return (found?.status, found?.result)
        }
        #expect(status(forbidden) == (.rejected, "Action non autorisée : door.open."))
        #expect(status(old).0 == .expired)
        #expect(status(unknownRoom) == (.failed, "Pièce introuvable : Garage."))
        #expect(house.calls == ["room Garage true -"])
    }

    @Test func alreadyCompletedCommandsAreIgnored() async {
        let house = FakeHouse()
        let runner = CommandRunner(commands: DemoCommandsService(), house: house, clock: clock)
        var done = command("all.off")
        done.status = .done
        await runner.handle(done)
        #expect(house.calls.isEmpty)
    }

    @Test func unsentStatusIsRetriedWithoutRunningAgain() async {
        let commands = FlakyCommandsService()
        let house = FakeHouse()
        let runner = CommandRunner(commands: commands, house: house, clock: clock)
        let allOff = command("all.off")
        commands.failWrites = true
        await runner.handle(allOff)
        #expect(commands.completions.isEmpty)
        commands.failWrites = false
        await runner.handle(allOff)
        #expect(house.calls == ["allOff"])
        #expect(commands.completions.map(\.1) == [.done])
    }

    @Test func runnerConsumesTheStream() async throws {
        let commands = DemoCommandsService()
        let house = FakeHouse()
        let runner = CommandRunner(commands: commands, house: house, clock: clock)
        runner.start()
        commands.submit(command("music.pause"))
        for _ in 0..<200 where house.calls.isEmpty {
            await Task.yield()
        }
        runner.stop()
        #expect(house.calls == ["music pause"])
    }

    @Test func demoContainerRunsSubmittedCommands() async throws {
        let services = AppServices(environment: .preview())
        await services.start()
        guard let demo = services.supabase.commands as? DemoCommandsService else {
            Issue.record("Le simulateur doit être en Démo")
            return
        }
        let allOff = RemoteCommand(id: UUID(), action: "all.off", params: [:], status: .pending, result: nil, source: "totem",
                                   createdAt: services.environment.clock.now)
        demo.submit(allOff)
        for _ in 0..<500 where demo.recentCommands.first?.status == .pending {
            await Task.yield()
        }
        #expect(demo.recentCommands.first?.status == .done)
        #expect(services.hue.lights.filter(\.isOn).map(\.id) == ["demo-prise-chargeur"])
    }
}
