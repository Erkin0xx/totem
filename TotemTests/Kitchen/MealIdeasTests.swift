import Foundation
import Testing
@testable import Totem

struct RecipeCaloriesTests {
    @Test func missingCaloriesShowNothing() {
        #expect(RecipeCalories.resolve(perServing: nil, total: nil, servings: 4) == nil)
        let recipe = Recipe(id: UUID(), title: "Soupe", servings: 2, ingredients: [], steps: [], createdAt: .now)
        #expect(recipe.calories == nil)
    }

    @Test func oneValueGivesTheOther() {
        #expect(RecipeCalories.resolve(perServing: 520, total: nil, servings: 4) == RecipeCalories(perServing: 520, total: 2080))
        #expect(RecipeCalories.resolve(perServing: nil, total: 1000, servings: 3) == RecipeCalories(perServing: 333, total: 1000))
        #expect(RecipeCalories.resolve(perServing: nil, total: 1001, servings: 2) == RecipeCalories(perServing: 501, total: 1001))
    }

    @Test func bothValuesAreKeptAsGiven() {
        #expect(RecipeCalories.resolve(perServing: 500, total: 1800, servings: 4) == RecipeCalories(perServing: 500, total: 1800))
    }

    @Test func frenchFormatting() {
        #expect(RecipeCalories(perServing: 520, total: 2080).text == "520\u{00A0}kcal par portion · 2\u{202F}080\u{00A0}kcal au total")
        #expect(NutritionFormat.grouped(0) == "0")
        #expect(NutritionFormat.grouped(999) == "999")
        #expect(NutritionFormat.grouped(1000) == "1\u{202F}000")
        #expect(NutritionFormat.grouped(1_234_567) == "1\u{202F}234\u{202F}567")
        #expect(NutritionFormat.grouped(-12_480) == "-12\u{202F}480")
    }
}

struct RecipeFavoritesTests {
    func recipe(_ id: Int, ageHours: Double, favorite: Bool = false) -> Recipe {
        Recipe(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", id))!, title: "Recette \(id)", servings: 2,
               ingredients: [], steps: [RecipeStep(text: "Cuire", durationSec: nil)],
               createdAt: iso("2026-12-08T12:00:00Z").addingTimeInterval(-ageHours * 3600), isFavorite: favorite)
    }

    @Test func oldFavoritesStayInTheListWithoutDuplicates() {
        let recent = [recipe(1, ageHours: 1), recipe(2, ageHours: 2, favorite: true)]
        let favorites = [recipe(2, ageHours: 2, favorite: true), recipe(3, ageHours: 5000, favorite: true)]
        let merged = RecipeListRules.merged(recent: recent, favorites: favorites)
        #expect(merged.map(\.title) == ["Recette 1", "Recette 2", "Recette 3"])
    }

    @Test func favoritesFilter() {
        let list = [recipe(1, ageHours: 1), recipe(2, ageHours: 2, favorite: true)]
        #expect(RecipeListRules.filtered(list, .favorites).map(\.title) == ["Recette 2"])
        #expect(RecipeListRules.filtered(list, .all).count == 2)
    }
}

struct MealIdeaRulesTests {
    static let now = iso("2026-12-08T18:00:00Z")

    func idea(status: MealIdeaStatus = .proposed, steps: [RecipeStep] = [RecipeStep(text: "Mijoter", durationSec: 900)],
              recipeId: UUID? = nil, created: TimeInterval = 0) -> MealIdea {
        MealIdea(id: UUID(uuidString: "7A2D3B20-0000-4000-8000-000000000001")!, title: "Curry de pois chiches", description: nil,
                 servings: 4,
                 ingredients: [Ingredient(name: "Pois chiches", quantity: "2 boîtes"), Ingredient(name: "Lait de coco", quantity: "40 cl"),
                               Ingredient(name: "Riz", quantity: "300 g")],
                 steps: steps, kcalPerServing: 540, status: status, rejectionReason: nil, recipeId: recipeId, respondedAt: nil,
                 createdAt: Self.now.addingTimeInterval(created))
    }

    func item(_ label: String, checked: Bool = false) -> ShoppingItem {
        ShoppingItem(id: UUID(), label: label, quantity: nil, recipeId: nil, checked: checked, createdAt: Self.now)
    }

    @Test func acceptingAddsIngredientsWithTheExistingDeduplication() throws {
        let existing = [item("riz"), item("Lait de coco", checked: true)]
        let plan = try MealIdeaRules.acceptance(of: idea(), createRecipe: false, existing: existing, existingRecipeIds: [], now: Self.now)
        #expect(plan.recipe == nil)
        #expect(plan.recipeId == nil)
        #expect(plan.shopping.additions.map(\.label) == ["Pois chiches", "Lait de coco"])
        #expect(plan.shopping.additions.allSatisfy { $0.recipeId == nil })
        #expect(plan.shopping.alreadyListed == ["Riz"])
        #expect(plan.summary == "Idée acceptée. 2 articles ajoutés, 1 déjà dans la liste.")
    }

    @Test func acceptingCanCreateTheRecipeWithTheIdeaId() throws {
        let source = idea()
        let plan = try MealIdeaRules.acceptance(of: source, createRecipe: true, existing: [], existingRecipeIds: [], now: Self.now)
        let recipe = try #require(plan.recipe)
        #expect(recipe.id == source.id)
        #expect(recipe.title == "Curry de pois chiches")
        #expect(recipe.servings == 4)
        #expect(recipe.kcalPerServing == 540)
        #expect(recipe.steps.count == 1)
        #expect(recipe.createdAt == Self.now)
        #expect(plan.shopping.additions.allSatisfy { $0.recipeId == source.id })
        #expect(plan.summary.hasPrefix("Idée acceptée, recette ajoutée."))
    }

    @Test func retryAfterAnInterruptionReusesTheRecipe() throws {
        let source = idea()
        let plan = try MealIdeaRules.acceptance(of: source, createRecipe: true, existing: [], existingRecipeIds: [source.id], now: Self.now)
        #expect(plan.recipe == nil)
        #expect(plan.recipeId == source.id)
    }

    @Test func noStepsMeansNoRecipe() throws {
        let plan = try MealIdeaRules.acceptance(of: idea(steps: []), createRecipe: true, existing: [], existingRecipeIds: [], now: Self.now)
        #expect(plan.recipe == nil)
        #expect(plan.shopping.additions.count == 3)
    }

    @Test func alreadyAnsweredIdeasAreRefused() {
        #expect(throws: MealIdeaError.alreadyAnswered) {
            try MealIdeaRules.acceptance(of: idea(status: .accepted), createRecipe: false, existing: [], existingRecipeIds: [], now: Self.now)
        }
        #expect(throws: MealIdeaError.alreadyAnswered) {
            try MealIdeaRules.rejection(of: idea(status: .rejected), choice: nil, ingredient: nil, existing: [])
        }
    }

    @Test func invalidStepsAreRefusedByTheRecipeContract() {
        #expect(throws: ContractError.invalid("étape")) {
            try MealIdeaRules.acceptance(of: idea(steps: [RecipeStep(text: "  ", durationSec: nil)]), createRecipe: true,
                                         existing: [], existingRecipeIds: [], now: Self.now)
        }
    }

    @Test func rejectionWithoutReason() throws {
        let plan = try MealIdeaRules.rejection(of: idea(), choice: nil, ingredient: nil, existing: [])
        #expect(plan == MealRejectionPlan(reason: nil, preference: nil))
    }

    @Test func passingReasonsAreKeptButDoNotBecomePreferences() throws {
        for choice in [MealRejectionChoice.notNow, .alreadyEaten] {
            let plan = try MealIdeaRules.rejection(of: idea(), choice: choice, ingredient: nil, existing: [])
            #expect(plan.reason == choice.label)
            #expect(plan.preference == nil)
        }
    }

    @Test func lastingReasonsFeedFoodPreferences() throws {
        let source = idea()
        let long = try MealIdeaRules.rejection(of: source, choice: .tooLong, ingredient: nil, existing: [])
        #expect(long.reason == "Trop long à préparer")
        #expect(long.preference == FoodPreferenceDraft(kind: .note, value: "Plats rapides à préparer de préférence", mealIdeaId: source.id))

        let heavy = try MealIdeaRules.rejection(of: source, choice: .tooHeavy, ingredient: nil, existing: [])
        #expect(heavy.preference?.kind == .note)

        let dish = try MealIdeaRules.rejection(of: source, choice: .dislikeDish, ingredient: nil, existing: [])
        #expect(dish.preference == FoodPreferenceDraft(kind: .dislike, value: "Curry de pois chiches", mealIdeaId: source.id))

        let ingredient = try MealIdeaRules.rejection(of: source, choice: .dislikeIngredient, ingredient: " Lait de coco ", existing: [])
        #expect(ingredient.reason == "Je n'aime pas un ingrédient (Lait de coco)")
        #expect(ingredient.preference == FoodPreferenceDraft(kind: .dislike, value: "Lait de coco", mealIdeaId: source.id))
    }

    @Test func dislikedIngredientMustBeChosen() {
        #expect(throws: MealIdeaError.missingIngredient) {
            try MealIdeaRules.rejection(of: idea(), choice: .dislikeIngredient, ingredient: "  ", existing: [])
        }
    }

    @Test func knownPreferenceIsNotAddedTwice() throws {
        let known = FoodPreference(id: UUID(), kind: .dislike, value: "lait de COCO", source: "claude", mealIdeaId: nil, createdAt: Self.now)
        let plan = try MealIdeaRules.rejection(of: idea(), choice: .dislikeIngredient, ingredient: "Lait de coco", existing: [known])
        #expect(plan.reason == "Je n'aime pas un ingrédient (Lait de coco)")
        #expect(plan.preference == nil)
        // Même valeur, autre sorte : ajoutée.
        let like = FoodPreference(id: UUID(), kind: .like, value: "Curry de pois chiches", source: "claude", mealIdeaId: nil, createdAt: Self.now)
        #expect(try MealIdeaRules.rejection(of: idea(), choice: .dislikeDish, ingredient: nil, existing: [like]).preference != nil)
    }

    @Test func pendingIdeasComeFirstThenRecentAnswers() {
        var answered = idea(status: .accepted, created: -7200)
        answered.id = UUID()
        answered.respondedAt = Self.now.addingTimeInterval(-60)
        var older = idea(created: -3600)
        older.id = UUID()
        older.title = "Plus ancienne"
        let newer = idea(created: 0)
        let ordered = MealIdeaRules.ordered([answered, older, newer])
        #expect(ordered.map(\.id) == [newer.id, older.id, answered.id])
        #expect(MealIdeaRules.pendingCount(ordered) == 2)

        let many = (0..<15).map { index -> MealIdea in
            var item = idea(status: .rejected, created: Double(-index))
            item.id = UUID()
            return item
        }
        #expect(MealIdeaRules.ordered(many).count == MealIdeaRules.answeredShown)
    }
}
