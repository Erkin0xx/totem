import Foundation
import Supabase
import Testing
@testable import Totem

struct MealRowsTests {
    func recipe(_ json: String) throws -> Recipe {
        try SupabaseRowDecoding.decode(RecipeRow.self, from: Data(json.utf8)).model
    }

    func gratin(_ extra: String) -> String {
        SupabaseRowsTests.gratinJSON.replacingOccurrences(of: #""servings": 4,"#, with: #""servings": 4, \#(extra),"#)
    }

    @Test func recipeWithoutCaloriesNorFavoriteColumns() throws {
        let model = try recipe(SupabaseRowsTests.gratinJSON)
        #expect(model.kcalPerServing == nil)
        #expect(model.kcalTotal == nil)
        #expect(model.isFavorite == false)
        #expect(model.calories == nil)
    }

    @Test func recipeCaloriesAndFavorite() throws {
        let model = try recipe(gratin(#""kcal_per_serving": 410, "kcal_total": null, "is_favorite": true"#))
        #expect(model.kcalPerServing == 410)
        #expect(model.kcalTotal == nil)
        #expect(model.isFavorite)
        #expect(model.calories == RecipeCalories(perServing: 410, total: 1640))
    }

    @Test(arguments: [#""kcal_per_serving": "520""#, #""kcal_per_serving": 520.2"#])
    func caloriesMayArriveAsTextOrDecimal(_ field: String) throws {
        #expect(try recipe(gratin(field)).kcalPerServing == 520)
    }

    @Test(arguments: [#""kcal_per_serving": 0"#, #""kcal_per_serving": 9000"#, #""kcal_per_serving": "beaucoup""#,
                      #""kcal_per_serving": 1e20"#, #""kcal_per_serving": [1]"#, #""is_favorite": "oui""#])
    func unreadableOptionalFieldsDoNotLoseTheRecipe(_ field: String) throws {
        let model = try recipe(gratin(field))
        #expect(model.title == "Gratin")
        #expect(model.kcalPerServing == nil)
        #expect(model.isFavorite == false)
    }

    @Test func recipeRoundTripKeepsTheNewColumns() throws {
        let row = try SupabaseRowDecoding.decode(RecipeRow.self, from: Data(gratin(#""kcal_total": 1640, "is_favorite": true"#).utf8))
        let data = try JSONEncoder.supabaseRows.encode(row)
        #expect(try JSONDecoder.supabaseRows.decode(RecipeRow.self, from: data) == row)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(object?["kcal_per_serving"] is NSNull)
        #expect(object?["is_favorite"] as? Bool == true)
    }

    static let ideaJSON = """
    {"id": "7a2d3b20-0000-4000-8000-000000000001", "title": " Curry ", "description": "Rapide", "servings": 4,
     "ingredients": [{"name": "Pois chiches", "quantity": "2 boîtes"}, {"name": "Riz", "quantity": null}],
     "steps": [{"text": "Mijoter", "durationSec": 900}], "kcal_per_serving": 540, "status": "proposed",
     "rejection_reason": null, "recipe_id": null, "responded_at": null,
     "created_at": "2026-12-08T17:00:00.123456+00:00", "updated_at": "2026-12-08T17:00:00+00:00"}
    """

    func idea(_ old: String = "", _ new: String = "") throws -> MealIdea {
        let json = old.isEmpty ? Self.ideaJSON : Self.ideaJSON.replacingOccurrences(of: old, with: new)
        return try SupabaseRowDecoding.decode(MealIdeaRow.self, from: Data(json.utf8)).model
    }

    @Test func mealIdeaDecodes() throws {
        let model = try idea()
        #expect(model.title == "Curry")
        #expect(model.description == "Rapide")
        #expect(model.ingredients == [Ingredient(name: "Pois chiches", quantity: "2 boîtes"), Ingredient(name: "Riz", quantity: nil)])
        #expect(model.steps == [RecipeStep(text: "Mijoter", durationSec: 900)])
        #expect(model.kcalPerServing == 540)
        #expect(model.status == .proposed)
        #expect(model.canCreateRecipe)
        #expect(model.createdAt == iso("2026-12-08T17:00:00.123Z"))
    }

    @Test func minimalMealIdeaFromClaude() throws {
        let json = #"{"id": "7a2d3b20-0000-4000-8000-000000000009", "title": "Omelette", "status": "proposed", "created_at": "2026-12-08T17:00:00Z"}"#
        let model = try SupabaseRowDecoding.decode(MealIdeaRow.self, from: Data(json.utf8)).model
        #expect(model.servings == 2)
        #expect(model.ingredients.isEmpty)
        #expect(model.steps.isEmpty)
        #expect(!model.canCreateRecipe)
        #expect(model.kcalPerServing == nil)
        #expect(model.description == nil)
    }

    @Test func unreadableStepsOnlyPreventTheRecipe() throws {
        let model = try idea(#"[{"text": "Mijoter", "durationSec": 900}]"#, #"[{"texte": "Mijoter"}]"#)
        #expect(model.steps.isEmpty)
        #expect(model.ingredients.count == 2)
    }

    @Test func answeredIdea() throws {
        let json = Self.ideaJSON.replacingOccurrences(of: #""status": "proposed""#, with: #""status": "rejected""#)
            .replacingOccurrences(of: #""rejection_reason": null"#, with: #""rejection_reason": " Trop long ""#)
        let model = try SupabaseRowDecoding.decode(MealIdeaRow.self, from: Data(json.utf8)).model
        #expect(model.status == .rejected)
        #expect(model.rejectionReason == "Trop long")
    }

    @Test(arguments: [(#""status": "proposed""#, #""status": "maybe""#),
                      (#"[{"name": "Pois chiches", "quantity": "2 boîtes"}, {"name": "Riz", "quantity": null}]"#, #""pois""#),
                      (#""title": " Curry ","#, "")])
    func brokenIdeaIsSkippedNotTheWholeList(_ old: String, _ new: String) throws {
        let broken = Self.ideaJSON.replacingOccurrences(of: old, with: new).replacingOccurrences(of: "000000000001", with: "000000000002")
        let rows = try SupabaseRowDecoding.decodeList(MealIdeaRow.self, from: Data("[\(Self.ideaJSON), \(broken)]".utf8), table: "meal_ideas")
        #expect(rows.count == 1)
    }

    @Test func mealIdeaRoundTripAndKeys() throws {
        let row = try SupabaseRowDecoding.decode(MealIdeaRow.self, from: Data(Self.ideaJSON.utf8))
        let data = try JSONEncoder.supabaseRows.encode(row)
        #expect(try JSONDecoder.supabaseRows.decode(MealIdeaRow.self, from: data) == row)
        let keys = Set((try JSONSerialization.jsonObject(with: data) as? [String: Any])?.keys.map { $0 } ?? [])
        #expect(keys == Set(MealIdeaRow.CodingKeys.allCases.map(\.rawValue)))
    }

    @Test func foodPreferenceRow() throws {
        let json = #"{"id": "8a2d3b20-0000-4000-8000-000000000001", "kind": "dislike", "value": " Coriandre ", "source": "claude", "meal_idea_id": null, "created_at": "2026-12-08T17:00:00Z", "value_key": "coriandre"}"#
        let model = try SupabaseRowDecoding.decode(FoodPreferenceRow.self, from: Data(json.utf8)).model
        #expect(model.kind == .dislike)
        #expect(model.value == "Coriandre")
        let unknownKind = json.replacingOccurrences(of: #""dislike""#, with: #""allergy""#)
        #expect(throws: (any Error).self) { try SupabaseRowDecoding.decode(FoodPreferenceRow.self, from: Data(unknownKind.utf8)) }
        let row = FoodPreferenceRow(model)
        #expect(try JSONDecoder.supabaseRows.decode(FoodPreferenceRow.self, from: JSONEncoder.supabaseRows.encode(row)) == row)
    }
}

struct MealPayloadTests {
    private func json(_ value: some Encodable) throws -> String {
        String(decoding: try JSONEncoder.supabaseRows.encode(value), as: UTF8.self)
    }

    @Test func favoritePatch() throws {
        #expect(try json(RecipeFavoritePatch(isFavorite: true)) == #"{"is_favorite":true}"#)
    }

    @Test func answerAlwaysSendsReasonAndRecipe() throws {
        #expect(try json(MealIdeaAnswer(status: .rejected, rejectionReason: "Trop long", recipeId: nil))
            == #"{"recipe_id":null,"rejection_reason":"Trop long","status":"rejected"}"#)
        #expect(try json(MealIdeaAnswer(status: .accepted, rejectionReason: nil, recipeId: nil))
            == #"{"recipe_id":null,"rejection_reason":null,"status":"accepted"}"#)
    }

    @Test func preferenceInsertComesFromTotem() throws {
        let id = UUID(uuidString: "7a2d3b20-0000-4000-8000-000000000001")!
        #expect(try json(FoodPreferenceInsert(FoodPreferenceDraft(kind: .dislike, value: "Coriandre", mealIdeaId: id)))
            == #"{"kind":"dislike","meal_idea_id":"7A2D3B20-0000-4000-8000-000000000001","source":"totem","value":"Coriandre"}"#)
    }

    @Test func recipeInsertCarriesItsIdButNoDate() throws {
        let recipe = Recipe(id: UUID(uuidString: "7a2d3b20-0000-4000-8000-000000000001")!, title: "Curry", servings: 4,
                            ingredients: [Ingredient(name: "Riz", quantity: nil)], steps: [RecipeStep(text: "Cuire", durationSec: 660)],
                            createdAt: iso("2026-12-08T17:00:00Z"), kcalPerServing: 540)
        #expect(try json(RecipeInsert(recipe: recipe))
            == #"{"id":"7A2D3B20-0000-4000-8000-000000000001","ingredients":[{"name":"Riz","quantity":null}],"kcal_per_serving":540,"kcal_total":null,"servings":4,"steps":[{"durationSec":660,"text":"Cuire"}],"title":"Curry"}"#)
    }
}

@MainActor
struct MealServicesTests {
    func change(_ table: String, _ json: String) -> SupabaseTableChange {
        SupabaseTableChange(table: table, kind: .upsert(Data(json.utf8)))
    }

    /// Une table de 0002 absente fait échouer son canal, jamais celui de 0001.
    @Test func realtimeHasOneChannelPerMigration() throws {
        #expect(SupabaseRealtime.primary.name == "totem")
        #expect(SupabaseRealtime.primary.tables == ["recipes", "shopping_items", "messages", "commands", "presence_events"])
        let meals = try #require(SupabaseRealtime.channels.first { $0.name == "totem-repas" })
        #expect(meals.tables == ["meal_ideas", "food_preferences"])
        let tables = SupabaseRealtime.channels.flatMap(\.tables)
        #expect(Set(tables).count == tables.count)
        #expect(Set(SupabaseRealtime.channels.map(\.name)).count == SupabaseRealtime.channels.count)
        #expect(SupabaseBackend.tables == tables)
    }

    @Test func duplicatePreferenceCountsAsSuccess() {
        #expect(SupabaseServiceError.isUniqueViolation(PostgrestError(code: "23505", message: "duplicate key value violates unique constraint")))
        #expect(!SupabaseServiceError.isUniqueViolation(PostgrestError(code: "23514", message: "check constraint")))
        #expect(!SupabaseServiceError.isUniqueViolation(PostgrestError(message: "sans code")))
        #expect(!SupabaseServiceError.isUniqueViolation(URLError(.notConnectedToInternet)))
    }

    @Test func liveServiceFollowsMealTablesInRealtime() {
        let service = LiveRecipesService(backend: nil)
        #expect(service.tables.contains("meal_ideas") && service.tables.contains("food_preferences"))
        #expect(SupabaseBackend.tables.contains("meal_ideas") && SupabaseBackend.tables.contains("food_preferences"))
        service.apply(change("meal_ideas", MealRowsTests.ideaJSON))
        service.apply(change("meal_ideas", #"{"id": "bad"}"#))
        service.apply(change("food_preferences",
            #"{"id": "8a2d3b20-0000-4000-8000-000000000001", "kind": "like", "value": "Curry", "created_at": "2026-12-08T17:00:00Z"}"#))
        #expect(service.mealIdeas.map(\.title) == ["Curry"])
        #expect(service.foodPreferences.map(\.value) == ["Curry"])

        let answered = MealRowsTests.ideaJSON.replacingOccurrences(of: #""status": "proposed""#, with: #""status": "accepted""#)
        service.apply(change("meal_ideas", answered))
        #expect(service.mealIdeas.count == 1)
        #expect(service.mealIdeas.first?.status == .accepted)

        service.apply(SupabaseTableChange(table: "meal_ideas", kind: .delete(UUID(uuidString: "7a2d3b20-0000-4000-8000-000000000001")!)))
        #expect(service.mealIdeas.isEmpty)
        service.reset()
        #expect(service.foodPreferences.isEmpty)
    }

    @Test func liveServiceWithoutProjectRefusesToWrite() async {
        let service = LiveRecipesService(backend: nil)
        service.apply(change("meal_ideas", MealRowsTests.ideaJSON))
        let id = UUID(uuidString: "7a2d3b20-0000-4000-8000-000000000001")!
        await #expect(throws: SupabaseServiceError.notConfigured) { try await service.acceptMealIdea(id, createRecipe: true) }
        await #expect(throws: SupabaseServiceError.notConfigured) { try await service.rejectMealIdea(id, choice: nil, ingredient: nil) }
        await #expect(throws: SupabaseServiceError.notConfigured) { try await service.setFavorite(id, true) }
    }

    @Test func demoAcceptAddsShoppingAndRecipe() async throws {
        let service = DemoRecipesService(clock: TestClock(iso("2026-12-08T18:00:00Z")))
        let curry = try #require(service.mealIdeas.first { $0.title.hasPrefix("Curry") })
        let before = service.shoppingItems.count
        let summary = try await service.acceptMealIdea(curry.id, createRecipe: true)
        #expect(summary == "Idée acceptée, recette ajoutée. 6 articles ajoutés.")
        #expect(service.shoppingItems.count == before + 6)
        #expect(service.recipes.contains { $0.id == curry.id && $0.kcalPerServing == 540 })
        #expect(service.mealIdeas.first { $0.id == curry.id }?.status == .accepted)
        #expect(service.mealIdeas.first { $0.id == curry.id }?.recipeId == curry.id)
        await #expect(throws: MealIdeaError.alreadyAnswered) { try await service.acceptMealIdea(curry.id, createRecipe: true) }
    }

    @Test func demoAcceptWithoutRecipeSkipsWhatIsAlreadyListed() async throws {
        let service = DemoRecipesService(clock: TestClock(iso("2026-12-08T18:00:00Z")))
        let salmon = try #require(service.mealIdeas.first { $0.title.hasPrefix("Saumon") })
        let summary = try await service.acceptMealIdea(salmon.id, createRecipe: true)
        // « Pain » est déjà dans la liste de démo, et l'idée n'a pas d'étapes.
        #expect(summary == "Idée acceptée. 4 articles ajoutés, 1 déjà dans la liste.")
        #expect(!service.recipes.contains { $0.id == salmon.id })
    }

    @Test func demoRejectFeedsPreferencesOnce() async throws {
        let service = DemoRecipesService(clock: TestClock(iso("2026-12-08T18:00:00Z")))
        let curry = try #require(service.mealIdeas.first { $0.title.hasPrefix("Curry") })
        let before = service.foodPreferences.count
        try await service.rejectMealIdea(curry.id, choice: .dislikeIngredient, ingredient: "Épinards frais")
        let rejected = try #require(service.mealIdeas.first { $0.id == curry.id })
        #expect(rejected.status == .rejected)
        #expect(rejected.rejectionReason == "Je n'aime pas un ingrédient (Épinards frais)")
        #expect(service.foodPreferences.count == before + 1)
        #expect(service.foodPreferences.last?.source == "totem")
    }

    @Test func demoFavorites() async throws {
        let service = DemoRecipesService(clock: TestClock(iso("2026-12-08T18:00:00Z")))
        let rice = try #require(service.recipes.first { !$0.isFavorite })
        try await service.setFavorite(rice.id, true)
        #expect(RecipeListRules.filtered(service.recipes, .favorites).count == 2)
        await #expect(throws: ContractError.recipeNotFound) { try await service.setFavorite(UUID(), true) }
    }
}
