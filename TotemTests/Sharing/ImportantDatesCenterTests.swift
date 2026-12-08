import Foundation
import Testing
@testable import Totem

/// Notifier dont l'envoi peut échouer, pour vérifier les nouveaux essais.
@MainActor
@Observable
final class FlakyNotifier: NotifierService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    var recentMessages: [PushMessage] = []
    var fails = false
    var attempts = 0

    func send(_ message: PushMessage) async throws {
        attempts += 1
        if fails { throw URLError(.notConnectedToInternet) }
        recentMessages.insert(message, at: 0)
    }
}

@MainActor
struct ImportantDatesCenterTests {
    let store = InMemoryLocalStore()
    let clock = TestClock(iso("2027-03-07T09:30:00+01:00"))
    let notifier = FlakyNotifier()

    static let rencontre = ImportantDate(id: UUID(uuidString: "0D47E000-0000-4000-8000-000000000001")!,
                                         label: "Anniversaire de rencontre", year: 2023, month: 3, day: 14, isYearly: true,
                                         person: "Léa")

    func makeCenter(commands: any CommandsService, dates: [ImportantDate] = [rencontre]) throws -> ImportantDatesCenter {
        if !dates.isEmpty, store.load(ImportantDateList.self, key: ImportantDatesCenter.datesKey) == nil {
            try store.save(ImportantDateList(dates: dates), key: ImportantDatesCenter.datesKey)
        }
        let notifier = notifier
        return ImportantDatesCenter(store: store, clock: clock, time: .paris, seedDemo: false,
                                    notifier: { notifier }, commands: { commands })
    }

    @Test func oneReminderEvenAfterARestart() async throws {
        let commands = FlakyCommandsService()
        let center = try makeCenter(commands: commands)
        await center.check()
        await center.check()
        clock.advance(by: 86_400)
        await center.check()
        #expect(notifier.recentMessages.count == 1)
        #expect(notifier.recentMessages.first?.title == "Dans 7 jours : Anniversaire de rencontre")

        let restarted = try makeCenter(commands: commands)
        await restarted.check()
        #expect(notifier.recentMessages.count == 1)
    }

    @Test func withoutSupabaseTheReminderIsPlain() async throws {
        let center = try makeCenter(commands: LiveCommandsService(backend: nil, clock: clock))
        await center.check()
        let message = try #require(notifier.recentMessages.first)
        #expect(!message.body.contains("Claude"))
        let item = try #require(center.upcoming(now: clock.now).first)
        #expect(center.ideaStatus(for: item) == .none)
    }

    @Test func leapDayIsRemindedOnceOnFebruary21InACommonYear() async throws {
        clock.set(iso("2027-02-20T12:00:00+01:00"))
        let birthday = ImportantDate(label: "Anniversaire de Léa", year: 1996, month: 2, day: 29, isYearly: true, person: "Léa")
        let center = try makeCenter(commands: FlakyCommandsService(), dates: [birthday])
        await center.check()
        #expect(notifier.recentMessages.isEmpty)
        for _ in 0..<10 {
            clock.advance(by: 86_400)
            await center.check()
        }
        #expect(notifier.recentMessages.count == 1)
        #expect(notifier.recentMessages.first?.body.hasPrefix("Dimanche 28 février, avec Léa, 31 ans.") == true)
    }

    @Test func nothingIsSentAtNightTheReminderWaitsForMorning() async throws {
        clock.set(iso("2027-03-07T21:30:00+01:00"))
        let center = try makeCenter(commands: FlakyCommandsService())
        await center.check()
        #expect(notifier.attempts == 0)
        clock.set(iso("2027-03-08T09:00:00+01:00"))
        await center.check()
        #expect(notifier.recentMessages.first?.title == "Dans 6 jours : Anniversaire de rencontre")
    }

    @Test func aFailedPushIsRetriedLaterThenSentOnce() async throws {
        notifier.fails = true
        let center = try makeCenter(commands: FlakyCommandsService())
        await center.check()
        clock.advance(by: 60)
        await center.check()
        #expect(notifier.attempts == 1)
        notifier.fails = false
        clock.advance(by: ImportantDatesCenter.pushRetryInterval)
        await center.check()
        clock.advance(by: 60)
        await center.check()
        #expect(notifier.attempts == 2)
        #expect(notifier.recentMessages.count == 1)
    }

    @Test func claudeIdeaIsRequestedShownAndSentOnce() async throws {
        let commands = DemoCommandsService(clock: clock, answerDelay: .zero)
        let house = FakeHouse()
        let runner = CommandRunner(commands: commands, house: house, clock: clock)
        runner.start()
        let center = try makeCenter(commands: commands)
        await center.check()
        for _ in 0..<50 { await Task.yield() }
        runner.stop()

        let request = try #require(commands.recentCommands.first)
        #expect(request.action == ClaudeRequest.idea)
        #expect(request.source == "totem")
        #expect(request.params["label"] == .string("Anniversaire de rencontre"))
        // Le runner laisse la demande à Claude : rien n'est exécuté dans la maison.
        #expect(house.calls.isEmpty)
        #expect(request.status == .done)

        // Le faux Claude répond tout de suite : rappel puis idée dans la même passe.
        #expect(notifier.recentMessages.count == 2)
        #expect(notifier.recentMessages.last?.body.contains("Idée demandée à Claude") == true)
        let item = try #require(center.upcoming(now: clock.now).first)
        guard case .idea(let idea) = center.ideaStatus(for: item) else {
            Issue.record("Idée attendue")
            return
        }
        #expect(idea.contains("premier rendez-vous"))
        #expect(notifier.recentMessages.first?.title == "Idée pour Anniversaire de rencontre")
        #expect(notifier.recentMessages.first?.body == idea)

        clock.advance(by: 60)
        await center.check()
        #expect(notifier.recentMessages.count == 2)
        #expect(commands.recentCommands.filter { $0.action == ClaudeRequest.idea }.count == 1)
    }

    @Test func pendingRequestIsShownAsRequestedThenExpiresAfterTheDate() async throws {
        let commands = ManualClaudeCommands()
        let center = try makeCenter(commands: commands)
        await center.check()
        let id = try #require(commands.requested.first)
        let item = try #require(center.upcoming(now: clock.now).first)
        #expect(center.ideaStatus(for: item) == .requested)

        clock.set(iso("2027-03-15T10:00:00+01:00"))
        await center.check()
        let completed = commands.completions.map(\.0)
        let status = commands.completions.first?.1
        #expect(completed == [id])
        #expect(status == .expired)
        #expect(center.state.entries.values.allSatisfy { $0.requestClosed })
    }

    @Test func failedRequestIsRetriedHourlyWhileSupabaseIsAvailable() async throws {
        let commands = ManualClaudeCommands()
        commands.failRequests = true
        let center = try makeCenter(commands: commands)
        await center.check()
        #expect(notifier.recentMessages.first?.body.contains("Claude") == false)
        commands.failRequests = false
        clock.advance(by: 30 * 60)
        await center.check()
        #expect(commands.requested.isEmpty)
        clock.advance(by: 31 * 60)
        await center.check()
        #expect(commands.requested.count == 1)
        let item = try #require(center.upcoming(now: clock.now).first)
        #expect(center.ideaStatus(for: item) == .requested)
        clock.advance(by: 2 * 3600)
        await center.check()
        #expect(commands.requested.count == 1)
        #expect(notifier.recentMessages.count == 1)
    }

    @Test func expiredRequestIsClosedOnlyOnceTheDatabaseAgrees() async throws {
        let commands = ManualClaudeCommands()
        let center = try makeCenter(commands: commands)
        await center.check()
        commands.failCompletes = true
        clock.set(iso("2027-03-15T10:00:00+01:00"))
        await center.check()
        #expect(center.state.entries.values.allSatisfy { !$0.requestClosed })
        commands.failCompletes = false
        clock.advance(by: 30 * 60)
        await center.check()
        #expect(commands.completions.isEmpty)
        clock.advance(by: 31 * 60)
        await center.check()
        #expect(commands.completions.count == 1)
        #expect(center.state.entries.values.allSatisfy { $0.requestClosed })
    }

    @Test func remoteLookupIsThrottled() async throws {
        let commands = ManualClaudeCommands()
        let center = try makeCenter(commands: commands)
        await center.check()
        for _ in 0..<30 {
            clock.advance(by: 60)
            await center.check()
        }
        #expect(commands.lookups == 0)
        clock.advance(by: 31 * 60)
        await center.check()
        #expect(commands.lookups == 1)
    }

    @Test func editingTheListPersistsAndRejectsInvalidDates() throws {
        let center = try makeCenter(commands: FlakyCommandsService(), dates: [])
        #expect(center.dates.isEmpty)
        #expect(!center.save(ImportantDate(label: " ", year: 2027, month: 3, day: 1, isYearly: true)))
        var date = ImportantDate(label: "Fête", year: 2027, month: 6, day: 1, isYearly: false)
        #expect(center.save(date))
        date.label = "Fête des voisins"
        #expect(center.save(date))
        let reloaded = try makeCenter(commands: FlakyCommandsService(), dates: [])
        #expect(reloaded.dates.map(\.label) == ["Fête des voisins"])
        reloaded.remove(date.id)
        #expect(try makeCenter(commands: FlakyCommandsService(), dates: []).dates.isEmpty)
    }

    @Test func demoDatesShowAReminderOnTheHomePage() {
        let dates = ImportantDatesCenter.demoDates(now: clock.now, time: .paris)
        let soon = ImportantDateRules.upcoming(dates, now: clock.now, time: .paris, withinDays: ImportantDateRules.reminderLeadDays)
        #expect(soon.map(\.date.label) == ["Anniversaire de rencontre"])
        #expect(soon.first?.years == 3)
    }
}

/// Commandes où Claude ne répond jamais : compte les demandes, relectures et clôtures.
@MainActor
@Observable
final class ManualClaudeCommands: CommandsService {
    let mode = ServiceMode.live
    let health = ServiceHealth.ok
    var recentCommands: [RemoteCommand] = []
    var requested: [UUID] = []
    var lookups = 0
    var completions: [(RemoteCommand.ID, CommandStatus, String?)] = []
    var failRequests = false
    var failCompletes = false

    func start() async {}
    func stop() {}
    func pendingCommands() -> AsyncStream<RemoteCommand> { AsyncStream { $0.finish() } }

    func complete(_ id: RemoteCommand.ID, status: CommandStatus, result: String?) async throws {
        if failCompletes { throw URLError(.notConnectedToInternet) }
        completions.append((id, status, result))
    }

    func requestFromClaude(action: String, params: [String: JSONValue]) async throws -> RemoteCommand.ID {
        if failRequests { throw SupabaseServiceError.signedOut }
        let id = UUID()
        requested.append(id)
        return id
    }

    func fetchCommand(_ id: RemoteCommand.ID) async -> RemoteCommand? {
        lookups += 1
        return nil
    }
}
