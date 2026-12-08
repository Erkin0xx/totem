import Foundation
import Testing
@testable import Totem

struct SupabaseDateTests {
    @Test func postgresMicrosecondsWithOffset() {
        #expect(SupabaseDate.parse("2026-12-06T21:00:00.123456+00:00") == iso("2026-12-06T21:00:00.123Z"))
        #expect(SupabaseDate.parse("2026-12-06T22:00:00+01:00") == iso("2026-12-06T21:00:00Z"))
    }

    @Test(arguments: [
        "2026-12-06T21:00:00Z",
        "2026-12-06T21:00:00.0Z",
        "2026-12-06T21:00:00.000000+00:00",
        "2026-12-06 21:00:00+00",
        "2026-12-06T22:30:00+0130",
        "2026-12-06T21:00:00",
        "2026-12-06T21:00",
    ])
    func acceptedShapes(_ text: String) {
        #expect(SupabaseDate.parse(text) == iso("2026-12-06T21:00:00Z"))
    }

    @Test(arguments: ["demain", "2026-12-07", "2026-02-30T10:00:00Z", "2026-12-06T25:00:00Z", "2026-12-06T21:00:00.Z", "2026-12-06T21:00:00+1"])
    func refusedShapes(_ text: String) {
        #expect(SupabaseDate.parse(text) == nil)
    }

    @Test func timeZoneCanBeRequired() {
        #expect(SupabaseDate.parse("2026-12-07T08:00:00", requireTimeZone: true) == nil)
        #expect(SupabaseDate.parse("2026-12-07T08:00:00+01:00", requireTimeZone: true) == iso("2026-12-07T07:00:00Z"))
    }

    @Test func formatReadsBack() {
        let date = iso("2026-12-06T21:00:00.123Z")
        #expect(SupabaseDate.format(date) == "2026-12-06T21:00:00.123Z")
        #expect(SupabaseDate.parse(SupabaseDate.format(date)) == date)
    }

    @Test func numericMayArriveAsText() throws {
        let values = try JSONDecoder().decode([FlexibleDouble].self, from: Data(#"["12.50", "0.00", 3]"#.utf8))
        #expect(values.map(\.value) == [12.5, 0, 3])
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([FlexibleDouble].self, from: Data(#"["douze"]"#.utf8))
        }
    }
}

struct SupabaseRowsTests {
    static let gratinJSON = """
    {"id": "6f1c2a10-0000-4000-8000-000000000001", "title": " Gratin ", "servings": 4,
     "ingredients": [{"name": "Pommes de terre", "quantity": "1 kg"}],
     "steps": [{"text": "Cuire au four", "durationSec": 3600}],
     "created_at": "2026-12-06T21:00:00.123456+00:00"}
    """

    @Test func recipeRowDecodes() throws {
        let row = try SupabaseRowDecoding.decode(RecipeRow.self, from: Data(Self.gratinJSON.utf8))
        let recipe = row.model
        #expect(recipe.title == "Gratin")
        #expect(recipe.servings == 4)
        #expect(recipe.ingredients == [Ingredient(name: "Pommes de terre", quantity: "1 kg")])
        #expect(recipe.steps == [RecipeStep(text: "Cuire au four", durationSec: 3600)])
        #expect(recipe.createdAt == iso("2026-12-06T21:00:00.123Z"))
    }

    @Test func invalidJSONBColumnsAreRefused() {
        let wrongStepKey = Self.gratinJSON.replacingOccurrences(of: #""text": "Cuire"#, with: #""texte": "Cuire"#)
        #expect(throws: (any Error).self) { try SupabaseRowDecoding.decode(RecipeRow.self, from: Data(wrongStepKey.utf8)) }
        let ingredientsAsText = Self.gratinJSON.replacingOccurrences(
            of: #"[{"name": "Pommes de terre", "quantity": "1 kg"}]"#, with: #""farine""#)
        #expect(throws: (any Error).self) { try SupabaseRowDecoding.decode(RecipeRow.self, from: Data(ingredientsAsText.utf8)) }
    }

    @Test func invalidRowIsSkippedNotTheWholeList() throws {
        let broken = Self.gratinJSON.replacingOccurrences(of: #""text": "Cuire"#, with: #""texte": "Cuire"#)
            .replacingOccurrences(of: "000000000001", with: "000000000002")
        let rows = try SupabaseRowDecoding.decodeList(RecipeRow.self, from: Data("[\(Self.gratinJSON), \(broken)]".utf8), table: "recipes")
        #expect(rows.map(\.id) == [UUID(uuidString: "6f1c2a10-0000-4000-8000-000000000001")!])
    }

    func gratin(replacing old: String, with new: String) -> Data {
        Data(Self.gratinJSON.replacingOccurrences(of: old, with: new).utf8)
    }

    @Test func numericQuantityIsReadAsText() throws {
        let two = try SupabaseRowDecoding.decode(RecipeRow.self, from: gratin(replacing: #""quantity": "1 kg""#, with: #""quantity": 2"#))
        #expect(two.model.ingredients.first?.quantity == "2")
        let huge = try SupabaseRowDecoding.decode(RecipeRow.self, from: gratin(replacing: #""quantity": "1 kg""#, with: #""quantity": 1e20"#))
        #expect(huge.model.ingredients.first?.quantity == "1e+20")
    }

    @Test func nullDurationMeansNoTimer() throws {
        let row = try SupabaseRowDecoding.decode(RecipeRow.self, from: gratin(replacing: #""durationSec": 3600"#, with: #""durationSec": null"#))
        #expect(row.model.steps.first?.durationSec == nil)
    }

    @Test(arguments: [#""durationSec": 0"#, #""durationSec": 86401"#, #""durationSec": 1e20"#, #""durationSec": -1e20"#, #""durationSec": "vite""#])
    func outOfRangeDurationRefusesTheRowWithoutCrashing(_ duration: String) throws {
        #expect(throws: (any Error).self) {
            try SupabaseRowDecoding.decode(RecipeRow.self, from: gratin(replacing: #""durationSec": 3600"#, with: duration))
        }
        let list = "[\(String(decoding: gratin(replacing: #""durationSec": 3600"#, with: duration), as: UTF8.self))]"
        #expect(try SupabaseRowDecoding.decodeList(RecipeRow.self, from: Data(list.utf8), table: "recipes").isEmpty)
    }

    @Test func hugeServingsRefusesTheRowWithoutCrashing() {
        #expect(throws: (any Error).self) {
            try SupabaseRowDecoding.decode(RecipeRow.self, from: gratin(replacing: #""servings": 4"#, with: #""servings": 1e20"#))
        }
    }

    @Test func shoppingItemRow() throws {
        let json = #"{"id": "11111111-1111-4111-8111-111111111111", "label": "Pain", "quantity": null, "recipe_id": null, "checked": false, "created_at": "2026-12-06T22:00:00+01:00", "updated_at": "2026-12-06T22:00:00+01:00"}"#
        let item = try SupabaseRowDecoding.decode(ShoppingItemRow.self, from: Data(json.utf8)).model
        #expect(item.createdAt == iso("2026-12-06T21:00:00Z"))
        #expect(item.recipeId == nil)
        #expect(item.quantity == nil)
    }

    @Test func messageRowAndUnreadableDates() throws {
        func message(_ showFrom: String) throws -> Message {
            let json = #"{"id": "22222222-2222-4222-8222-222222222222", "text": "Coucou", "author": null, "show_from": "\#(showFrom)", "expires_at": null, "created_at": "2026-12-06T12:00:00Z"}"#
            return try SupabaseRowDecoding.decode(MessageRow.self, from: Data(json.utf8)).model
        }
        #expect(try message("2026-12-07T08:00+01:00").showFrom == iso("2026-12-07T07:00:00Z"))
        let now = iso("2026-12-06T12:00:00Z")
        #expect(!isMessageVisible(try message("demain"), at: now))
        #expect(!isMessageVisible(try message("bientot"), at: now))
    }

    @Test func unreadableExpiryHidesTheMessage() throws {
        let json = #"{"id": "22222222-2222-4222-8222-222222222222", "text": "Coucou", "show_from": null, "expires_at": "bientot", "created_at": "2026-12-06T12:00:00Z"}"#
        let message = try SupabaseRowDecoding.decode(MessageRow.self, from: Data(json.utf8)).model
        #expect(!isMessageVisible(message, at: iso("2026-12-06T12:00:00Z")))
    }

    @Test func commandAndPresenceRows() throws {
        let command = #"{"id": "33333333-3333-4333-8333-333333333333", "action": "room.set", "params": {"room": "Salon", "brightness": 40}, "status": "pending", "result": null, "source": "claude", "created_at": "2026-12-06T12:00:00.5+00:00", "updated_at": "2026-12-06T12:00:00Z"}"#
        let model = try SupabaseRowDecoding.decode(CommandRow.self, from: Data(command.utf8)).model
        #expect(model.params == ["room": .string("Salon"), "brightness": .number(40)])
        #expect(model.status == .pending)
        #expect(model.createdAt == iso("2026-12-06T12:00:00.500Z"))

        let unknownStatus = command.replacingOccurrences(of: #""pending""#, with: #""lost""#)
        #expect(throws: (any Error).self) { try SupabaseRowDecoding.decode(CommandRow.self, from: Data(unknownStatus.utf8)) }

        let presence = #"{"id": "44444444-4444-4444-8444-444444444444", "kind": "arrive", "source": "carplay", "created_at": "2026-12-06T12:00:00Z"}"#
        let event = try SupabaseRowDecoding.decode(PresenceEventRow.self, from: Data(presence.utf8)).model
        #expect(event.kind == .arrive && event.source == .carplay)
    }

    @Test func rowRoundTripIsExactAndKeysMatchTheMigration() throws {
        let recipe = try SupabaseRowDecoding.decode(RecipeRow.self, from: Data(Self.gratinJSON.utf8))
        let item = ShoppingItemRow(ShoppingItem(id: UUID(), label: "Lait", quantity: nil, recipeId: nil, checked: true,
                                                 createdAt: iso("2026-12-06T21:00:00.123Z")))
        let message = MessageRow(Message(id: UUID(), text: "Salut", author: nil, showFrom: iso("2026-12-07T07:00:00Z"),
                                         expiresAt: nil, createdAt: iso("2026-12-06T21:00:00Z")))
        let command = CommandRow(RemoteCommand(id: UUID(), action: "all.off", params: [:], status: .done, result: "Tout est éteint.",
                                               source: "claude", createdAt: iso("2026-12-06T21:00:00Z")))
        let presence = PresenceEventRow(PresenceEvent(id: UUID(), kind: .leave, source: .wifi, createdAt: iso("2026-12-06T21:00:00Z")))

        #expect(try roundTrip(RecipeRow(recipe.model)) == RecipeRow(recipe.model))
        #expect(try roundTrip(item) == item)
        #expect(try roundTrip(message) == message)
        #expect(try roundTrip(command) == command)
        #expect(try roundTrip(presence) == presence)

        #expect(try keys(RecipeRow(recipe.model)) == Set(RecipeRow.CodingKeys.allCases.map(\.rawValue)))
        #expect(try keys(item) == ["id", "label", "quantity", "recipe_id", "checked", "created_at", "author"])
        #expect(try keys(message) == ["id", "text", "author", "show_from", "expires_at", "created_at"])
        #expect(try keys(command) == ["id", "action", "params", "status", "result", "source", "created_at"])
        #expect(try keys(presence) == ["id", "kind", "source", "created_at"])
    }

    private func roundTrip<Row: Codable>(_ row: Row) throws -> Row {
        try JSONDecoder.supabaseRows.decode(Row.self, from: JSONEncoder.supabaseRows.encode(row))
    }

    private func keys(_ value: some Encodable) throws -> Set<String> {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder.supabaseRows.encode(value)) as? [String: Any]
        return Set(object?.keys.map { $0 } ?? [])
    }
}

struct SupabasePayloadTests {
    private func json(_ value: some Encodable) throws -> String {
        String(decoding: try JSONEncoder.supabaseRows.encode(value), as: UTF8.self)
    }

    @Test func insertHasNoIdNorDateAndUsesSnakeCase() throws {
        let recipeId = UUID(uuidString: "6f1c2a10-0000-4000-8000-000000000001")!
        #expect(try json(ShoppingItemInsert(label: "Lait", quantity: "1 L", recipeId: recipeId))
            == #"{"label":"Lait","quantity":"1 L","recipe_id":"6F1C2A10-0000-4000-8000-000000000001"}"#)
        #expect(try json(ShoppingItemInsert(label: "Pain", quantity: nil, recipeId: nil))
            == #"{"label":"Pain","quantity":null,"recipe_id":null}"#)
    }

    @Test func patchSendsOnlyRequestedKeys() throws {
        #expect(try json(ShoppingItemPatch(checked: true)) == #"{"checked":true}"#)
        #expect(try json(ShoppingItemPatch(quantity: .some(nil))) == #"{"quantity":null}"#)
        #expect(try json(ShoppingItemPatch(label: "Beurre", quantity: "250 g")) == #"{"label":"Beurre","quantity":"250 g"}"#)
    }

    @Test func patchValidation() throws {
        #expect(throws: ContractError.nothingToChange) { try ShoppingItemPatch().validated() }
        #expect(throws: ContractError.invalid("libellé")) { try ShoppingItemPatch(label: "   ").validated() }
        #expect(try ShoppingItemPatch(label: " Beurre ").validated().label == "Beurre")
        #expect(try ShoppingItemPatch(quantity: "  ").validated().quantity == .some(nil))
    }

    @Test func patchAppliesOnlyRequestedFields() {
        let item = ShoppingItem(id: UUID(), label: "Lait", quantity: "1 L", recipeId: nil, checked: false, createdAt: .now)
        let changed = ShoppingItemPatch(checked: true).applied(to: item)
        #expect(changed.checked && changed.label == "Lait" && changed.quantity == "1 L")
        #expect(ShoppingItemPatch(quantity: .some(nil)).applied(to: item).quantity == nil)
    }

    @Test func commandCompletionAlwaysSendsResult() throws {
        #expect(try json(CommandCompletion(status: .done, result: nil)) == #"{"result":null,"status":"done"}"#)
        #expect(try json(CommandCompletion(status: .failed, result: String(repeating: "a", count: 3000))).count < 2100)
    }
}
