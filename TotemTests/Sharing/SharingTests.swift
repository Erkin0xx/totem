import Foundation
import Testing
@testable import Totem

struct SharingRowsTests {
    @Test func shoppingItemWithAuthorFromTheShortcut() throws {
        let json = """
        {"id": "6f1c2a10-0000-4000-8000-0000000000aa", "label": "Tomates cerises", "quantity": "1 barquette",
         "recipe_id": null, "checked": false, "created_at": "2026-12-08T17:02:00.123456+00:00",
         "updated_at": "2026-12-08T17:02:00.123456+00:00", "author": " Léa "}
        """
        let item = try SupabaseRowDecoding.decode(ShoppingItemRow.self, from: Data(json.utf8)).model
        #expect(item.label == "Tomates cerises")
        #expect(item.author == "Léa")
    }

    @Test func shoppingItemBeforeTheMigrationHasNoAuthor() throws {
        let json = """
        [{"id": "6f1c2a10-0000-4000-8000-0000000000ab", "label": "Pain", "quantity": null, "recipe_id": null,
          "checked": false, "created_at": "2026-12-08T17:02:00Z"},
         {"id": "6f1c2a10-0000-4000-8000-0000000000ac", "label": "Beurre", "quantity": null, "recipe_id": null,
          "checked": false, "created_at": "2026-12-08T17:03:00Z", "author": ""}]
        """
        let items = try SupabaseRowDecoding.decodeList(ShoppingItemRow.self, from: Data(json.utf8), table: "shopping_items").map(\.model)
        #expect(items.map(\.author) == [nil, nil])
    }

    @Test func messageFromTheShortcutKeepsItsAuthorAndExpiry() throws {
        let json = """
        {"id": "6f1c2a10-0000-4000-8000-0000000000ad", "text": "Je rentre vers 19 h.\\nBisous", "author": "Léa",
         "show_from": null, "expires_at": "2026-12-09T17:02:00.5+00:00", "created_at": "2026-12-08T17:02:00.5+00:00"}
        """
        let message = try SupabaseRowDecoding.decode(MessageRow.self, from: Data(json.utf8)).model
        #expect(message.author == "Léa")
        #expect(message.text == "Je rentre vers 19 h.\nBisous")
        #expect(isMessageVisible(message, at: iso("2026-12-09T17:00:00Z")))
        #expect(!isMessageVisible(message, at: iso("2026-12-09T17:03:00Z")))
    }

    @Test func claudeRequestInsertSendsOnlyActionParamsAndSource() throws {
        let payload = ClaudeRequestInsert(action: ClaudeRequest.idea, params: ["label": .string("Rencontre")])
        let object = try JSONSerialization.jsonObject(with: JSONEncoder.supabaseRows.encode(payload)) as? [String: Any]
        #expect(Set(object?.keys.map { $0 } ?? []) == ["action", "params", "source"])
        #expect(object?["source"] as? String == "totem")
        #expect(object?["action"] as? String == "claude.idea")
        #expect((ClaudeRequest.idea.range(of: #"^[a-z]+\.[a-z]+$"#, options: .regularExpression)) != nil)
    }
}

struct SharingRulesTests {
    func message(createdAt: Date) -> Message {
        Message(id: UUID(), text: "Coucou", author: "Léa", showFrom: nil, expiresAt: nil, createdAt: createdAt)
    }

    @Test func aMessageIsNewForFifteenMinutes() {
        let now = iso("2026-12-08T18:00:00+01:00")
        #expect(SharingRules.isNew(message(createdAt: now.addingTimeInterval(-14 * 60)), at: now))
        #expect(!SharingRules.isNew(message(createdAt: now.addingTimeInterval(-15 * 60)), at: now))
        #expect(SharingRules.isNew(message(createdAt: now.addingTimeInterval(120)), at: now))
    }

    @Test func shoppingDetailNamesTheAuthor() {
        let base = ShoppingItem(id: UUID(), label: "Lait", quantity: "1 L", recipeId: nil, checked: false,
                                createdAt: iso("2026-12-08T18:00:00+01:00"))
        var shared = base
        shared.author = "Léa"
        #expect(SharingRules.shoppingDetail(shared, recipeTitle: nil) == "1 L, par Léa")
        #expect(SharingRules.shoppingDetail(base, recipeTitle: "Gratin") == "1 L, Gratin")
        var bare = base
        bare.quantity = " "
        #expect(SharingRules.shoppingDetail(bare, recipeTitle: nil) == nil)
    }

    @Test func onlyClaudeActionsFromTotemAreRequests() {
        func command(_ action: String, source: String = "totem") -> RemoteCommand {
            RemoteCommand(id: UUID(), action: action, params: [:], status: .pending, result: nil, source: source,
                          createdAt: iso("2026-12-08T18:00:00+01:00"))
        }
        #expect(ClaudeRequest.isAddressedToClaude(command("claude.idea")))
        #expect(!ClaudeRequest.isAddressedToClaude(command("all.off")))
        #expect(!ClaudeRequest.isAddressedToClaude(command("claude.idea", source: "claude")))
        #expect(!ClaudeRequest.isAddressedToClaude(command("claude.idea", source: "ntfy")))
    }

    @Test func pendingCommandsAreDeliveredOldestFirst() {
        let base = iso("2026-12-08T18:00:00+01:00")
        let commands = [0, -60, -30].map { offset in
            RemoteCommand(id: UUID(), action: "all.off", params: [:], status: .pending, result: nil, source: "claude",
                          createdAt: base.addingTimeInterval(TimeInterval(offset)))
        }
        #expect(LiveCommandsService.deliveryOrder(commands).map(\.createdAt)
            == [base.addingTimeInterval(-60), base.addingTimeInterval(-30), base])
    }

    /// Clé SQL de `private.shopping_match_key`, rejouée en Swift : NFC, espaces réduits, minuscules
    /// ASCII seules (pire cas d'une collation C), puis la table de translate de la migration.
    static func sqlMatchKey(_ text: String) throws -> String {
        let body = try #require(SharingMigrationTests.functions.first { $0.name == "private.shopping_match_key" }?.body)
        let quoted = body.components(separatedBy: "'").enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
        let from = Array(try #require(quoted.first { $0.count > 50 }))
        let to = Array(try #require(quoted.last))
        let table = Dictionary(zip(from, to), uniquingKeysWith: { first, _ in first })
        let collapsed = text.precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let lowered = String(collapsed.map { $0.isASCII ? Character($0.lowercased()) : $0 })
        return String(lowered.map { table[$0] ?? $0 })
    }

    @Test(arguments: ["Crème fraîche", "  CRÈME   FRAÎCHE ", "Œufs", "Kőrözött", "Țuică", "ĞÖZLEME", "Pâtes complètes", "pain"])
    func sqlAndSwiftKeysAgree(_ label: String) throws {
        #expect(try Self.sqlMatchKey(label) == label.matchKey)
    }

    @Test func keysIgnoreDecompositionAndInvisibleSpacingDifferences() throws {
        let decomposed = "Cre" + String(UnicodeScalar(0x0300)!) + "me" + String(UnicodeScalar(0x00A0)!) + "fraiche"
        #expect(try Self.sqlMatchKey(decomposed) == "creme fraiche")
        #expect(decomposed.matchKey == "creme fraiche")
        #expect(try Self.sqlMatchKey("CRÈME  Fraîche") == Self.sqlMatchKey("creme fraiche"))
    }
}

@MainActor
struct ClaudeRequestRunnerTests {
    @Test func runnerLeavesRequestsToClaudePending() async {
        let clock = TestClock(iso("2026-12-06T21:00:00Z"))
        let commands = FlakyCommandsService()
        let house = FakeHouse()
        let runner = CommandRunner(commands: commands, house: house, clock: clock)
        let request = RemoteCommand(id: UUID(), action: ClaudeRequest.idea, params: [:], status: .pending, result: nil,
                                    source: "totem", createdAt: clock.now.addingTimeInterval(-3600))
        await runner.handle(request)
        #expect(house.calls.isEmpty)
        #expect(commands.completions.isEmpty)
    }

    @Test func claudeActionFromAnotherSourceIsRejectedByTheWhitelist() async {
        let clock = TestClock(iso("2026-12-06T21:00:00Z"))
        let commands = FlakyCommandsService()
        let house = FakeHouse()
        let runner = CommandRunner(commands: commands, house: house, clock: clock)
        await runner.handle(RemoteCommand(id: UUID(), action: ClaudeRequest.idea, params: [:], status: .pending, result: nil,
                                          source: "claude", createdAt: clock.now))
        let statuses = commands.completions.map(\.1)
        #expect(statuses == [.rejected])
        #expect(house.calls.isEmpty)
    }

    @Test func requestToClaudeExpiresAfterThirtyDaysOnlyOnce() async {
        let clock = TestClock(iso("2026-12-06T21:00:00Z"))
        let commands = FlakyCommandsService()
        let runner = CommandRunner(commands: commands, house: FakeHouse(), clock: clock)
        let request = RemoteCommand(id: UUID(), action: ClaudeRequest.idea, params: [:], status: .pending, result: nil,
                                    source: "totem", createdAt: clock.now.addingTimeInterval(-29 * 86_400))
        await runner.handle(request)
        #expect(commands.completions.isEmpty)
        clock.advance(by: 2 * 86_400)
        await runner.handle(request)
        await runner.handle(request)
        let statuses = commands.completions.map(\.1)
        #expect(statuses == [.expired])
    }

    @Test func defaultsKeepOtherImplementationsWorking() async {
        let commands = FlakyCommandsService()
        let known = RemoteCommand(id: UUID(), action: "all.off", params: [:], status: .done, result: nil, source: "claude",
                                  createdAt: iso("2026-12-06T21:00:00Z"))
        commands.recentCommands = [known]
        await #expect(throws: SupabaseServiceError.notConfigured) {
            try await commands.requestFromClaude(action: ClaudeRequest.idea, params: [:])
        }
        #expect(await commands.fetchCommand(known.id) == known)
        #expect(await commands.fetchCommand(UUID()) == nil)
    }

    @Test func liveServiceWithoutProjectRefusesRequests() async {
        let service = LiveCommandsService(backend: nil, clock: TestClock(iso("2026-12-06T21:00:00Z")))
        await #expect(throws: SupabaseServiceError.notConfigured) {
            try await service.requestFromClaude(action: ClaudeRequest.idea, params: [:])
        }
        #expect(await service.fetchCommand(UUID()) == nil)
    }
}

/// Relecture mécanique de supabase/migrations/0003_partage.sql : ce qu'un relecteur vérifierait à
/// la main. Aucun Postgres n'est lancé ; la validation de fond est dans docs/decisions/015.
struct SharingMigrationTests {
    static let sql: String = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "supabase/migrations/0003_partage.sql")
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }()

    /// Corps de chaque `create or replace function`, jusqu'au `$$;` de fin.
    static var functions: [(name: String, body: String)] {
        sql.components(separatedBy: "create or replace function ").dropFirst().map { chunk in
            let name = String(chunk.prefix { $0 != "(" })
            let body = chunk.components(separatedBy: "$$;").first ?? chunk
            return (name, body)
        }
    }

    @Test func migrationIsReadable() {
        #expect(!Self.sql.isEmpty)
        #expect(Self.functions.map(\.name) == ["private.device_token_author", "private.clean_shared_text",
                                               "private.shopping_match_key", "public.post_message", "public.add_shopping_item"])
    }

    @Test func everyFunctionPinsAnEmptySearchPath() {
        for function in Self.functions {
            #expect(function.body.contains("set search_path = ''"), "\(function.name)")
        }
    }

    @Test func publicRpcAreForAnonOnlyAndPrivateOnesForNobody() {
        for function in Self.functions {
            let revoke = "revoke execute on function \(function.name)("
            #expect(Self.sql.contains(revoke), "\(function.name) : droits par défaut non retirés")
            let grants = Self.sql.components(separatedBy: "\n").filter { $0.hasPrefix("grant execute on function \(function.name)(") }
            if function.name.hasPrefix("public.") {
                #expect(grants.count == 1 && grants[0].hasSuffix(" to anon;"), "\(function.name)")
            } else {
                #expect(grants.isEmpty, "\(function.name)")
            }
        }
    }

    @Test func noDynamicSqlAndAuthorNeverFromTheCaller() {
        #expect(!Self.sql.contains("execute format"))
        #expect(!Self.sql.contains("execute '"))
        for function in Self.functions where function.name.hasPrefix("public.") {
            let signature = function.body.prefix { $0 != ")" }
            #expect(!signature.contains("author"), "\(function.name)")
            #expect(function.body.contains("private.device_token_author(p_token, 'share')"), "\(function.name)")
            #expect(function.body.contains("security definer"), "\(function.name)")
        }
    }

    @Test func lengthsMatchTotemContracts() {
        #expect(Self.sql.contains("char_length(v_text) > 280"))
        #expect(Self.sql.contains("char_length(v_label) > \(Contract.labelMax)"))
        #expect(Self.sql.contains("char_length(v_quantity) > \(Contract.quantityMax)"))
        #expect(Self.sql.contains("between 1 and \(Contract.authorMax)"))
        #expect(280 <= Contract.messageMax)
    }

    @Test func accentTableMatchesSwiftFolding() throws {
        let body = try #require(Self.functions.first { $0.name == "private.shopping_match_key" }?.body)
        let quoted = body.components(separatedBy: "'").enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
        let from = try #require(quoted.first { $0.count > 50 })
        let to = try #require(quoted.last)
        #expect(from.count == to.count)
        for (source, target) in zip(from, to) {
            #expect(String(source).matchKey == String(target).matchKey, "\(source) -> \(target)")
        }
    }
}
