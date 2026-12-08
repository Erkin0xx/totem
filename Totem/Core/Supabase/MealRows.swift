import Foundation

/// Lignes et charges utiles de supabase/migrations/0002_sante_repas.sql.

/// Lecture des champs facultatifs : une valeur illisible ou hors bornes devient nil, la ligne reste.
enum SupabaseLenient {
    static func int<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, _ key: Key, in range: ClosedRange<Int>, table: String) -> Int? {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) == false else { return nil }
        if let raw = try? c.decode(FlexibleDouble.self, forKey: key),
           let value = Int(exactly: raw.value.rounded()), range.contains(value) {
            return value
        }
        Log.supabase.error("\(table, privacy: .public).\(key.stringValue, privacy: .public) illisible ou hors bornes, ignoré")
        return nil
    }
}

struct MealIdeaRow: Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    var description: String?
    var servings: Int
    var ingredients: [RecipeRow.IngredientJSON]
    var steps: [RecipeRow.StepJSON]
    var kcalPerServing: Int?
    var status: MealIdeaStatus
    var rejectionReason: String?
    var recipeId: UUID?
    var respondedAt: Date?
    var createdAt: Date

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, title, description, servings, ingredients, steps, status
        case kcalPerServing = "kcal_per_serving"
        case rejectionReason = "rejection_reason"
        case recipeId = "recipe_id"
        case respondedAt = "responded_at"
        case createdAt = "created_at"
    }

    init(_ idea: MealIdea) {
        id = idea.id
        title = idea.title
        description = idea.description
        servings = idea.servings
        ingredients = idea.ingredients.map { RecipeRow.IngredientJSON(name: $0.name, quantity: $0.quantity) }
        steps = idea.steps.map { RecipeRow.StepJSON(text: $0.text, durationSec: $0.durationSec) }
        kcalPerServing = idea.kcalPerServing
        status = idea.status
        rejectionReason = idea.rejectionReason
        recipeId = idea.recipeId
        respondedAt = idea.respondedAt
        createdAt = idea.createdAt
    }

    /// Titre, statut et date sont requis ; des ingrédients mal formés refusent la ligne (les ajouter
    /// aux courses serait faux). Le reste est facultatif : des étapes illisibles empêchent seulement
    /// de créer la recette.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        description = (try? c.decodeIfPresent(String.self, forKey: .description))?.nonEmptyTrimmed
        servings = SupabaseLenient.int(c, .servings, in: Contract.servingsRange, table: "meal_ideas") ?? 2
        ingredients = try c.decodeIfPresent([RecipeRow.IngredientJSON].self, forKey: .ingredients) ?? []
        do {
            steps = try c.decodeIfPresent([RecipeRow.StepJSON].self, forKey: .steps) ?? []
        } catch {
            Log.supabase.error("meal_ideas.steps illisibles, recette non créable")
            steps = []
        }
        kcalPerServing = SupabaseLenient.int(c, .kcalPerServing, in: RecipeCalories.perServingRange, table: "meal_ideas")
        status = try c.decode(MealIdeaStatus.self, forKey: .status)
        rejectionReason = (try? c.decodeIfPresent(String.self, forKey: .rejectionReason))?.nonEmptyTrimmed
        recipeId = try? c.decodeIfPresent(UUID.self, forKey: .recipeId)
        respondedAt = try? c.decodeIfPresent(Date.self, forKey: .respondedAt)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(description, forKey: .description)
        try c.encode(servings, forKey: .servings)
        try c.encode(ingredients, forKey: .ingredients)
        try c.encode(steps, forKey: .steps)
        try c.encode(kcalPerServing, forKey: .kcalPerServing)
        try c.encode(status, forKey: .status)
        try c.encode(rejectionReason, forKey: .rejectionReason)
        try c.encode(recipeId, forKey: .recipeId)
        try c.encode(respondedAt, forKey: .respondedAt)
        try c.encode(createdAt, forKey: .createdAt)
    }

    var model: MealIdea {
        MealIdea(id: id, title: title.trimmingCharacters(in: .whitespacesAndNewlines), description: description,
                 servings: servings,
                 ingredients: ingredients.compactMap { ingredient in
                     ingredient.name.nonEmptyTrimmed.map { Ingredient(name: $0, quantity: ingredient.quantity?.nonEmptyTrimmed) }
                 },
                 steps: steps.map { RecipeStep(text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines), durationSec: $0.durationSec) },
                 kcalPerServing: kcalPerServing, status: status, rejectionReason: rejectionReason,
                 recipeId: recipeId, respondedAt: respondedAt, createdAt: createdAt)
    }
}

struct FoodPreferenceRow: Codable, Hashable, Sendable {
    var id: UUID
    var kind: FoodPreferenceKind
    var value: String
    var source: String
    var mealIdeaId: UUID?
    var createdAt: Date

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, kind, value, source
        case mealIdeaId = "meal_idea_id"
        case createdAt = "created_at"
    }

    init(_ preference: FoodPreference) {
        id = preference.id
        kind = preference.kind
        value = preference.value
        source = preference.source
        mealIdeaId = preference.mealIdeaId
        createdAt = preference.createdAt
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(FoodPreferenceKind.self, forKey: .kind)
        value = try c.decode(String.self, forKey: .value)
        source = (try? c.decodeIfPresent(String.self, forKey: .source)) ?? "claude"
        mealIdeaId = try? c.decodeIfPresent(UUID.self, forKey: .mealIdeaId)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(value, forKey: .value)
        try c.encode(source, forKey: .source)
        try c.encode(mealIdeaId, forKey: .mealIdeaId)
        try c.encode(createdAt, forKey: .createdAt)
    }

    var model: FoodPreference {
        FoodPreference(id: id, kind: kind, value: value.trimmingCharacters(in: .whitespacesAndNewlines), source: source,
                       mealIdeaId: mealIdeaId, createdAt: createdAt)
    }
}

// MARK: Charges utiles d'écriture

/// Recette créée par Totem à partir d'une idée acceptée : l'id est choisi par Totem pour y
/// rattacher les courses dans la foulée, la date est posée par la base.
struct RecipeInsert: Encodable, Hashable, Sendable {
    var recipe: Recipe

    enum CodingKeys: String, CodingKey {
        case id, title, servings, ingredients, steps
        case kcalPerServing = "kcal_per_serving"
        case kcalTotal = "kcal_total"
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(recipe.id, forKey: .id)
        try c.encode(recipe.title, forKey: .title)
        try c.encode(recipe.servings, forKey: .servings)
        try c.encode(recipe.ingredients.map { RecipeRow.IngredientJSON(name: $0.name, quantity: $0.quantity) }, forKey: .ingredients)
        try c.encode(recipe.steps.map { RecipeRow.StepJSON(text: $0.text, durationSec: $0.durationSec) }, forKey: .steps)
        try c.encode(recipe.kcalPerServing, forKey: .kcalPerServing)
        try c.encode(recipe.kcalTotal, forKey: .kcalTotal)
    }
}

struct RecipeFavoritePatch: Encodable, Hashable, Sendable {
    var isFavorite: Bool

    enum CodingKeys: String, CodingKey {
        case isFavorite = "is_favorite"
    }
}

/// Réponse de Totem à une idée ; `responded_at` est posé par la base.
struct MealIdeaAnswer: Encodable, Hashable, Sendable {
    var status: MealIdeaStatus
    var rejectionReason: String?
    var recipeId: UUID?

    enum CodingKeys: String, CodingKey {
        case status
        case rejectionReason = "rejection_reason"
        case recipeId = "recipe_id"
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(status, forKey: .status)
        try c.encode(rejectionReason, forKey: .rejectionReason)
        try c.encode(recipeId, forKey: .recipeId)
    }
}

struct FoodPreferenceInsert: Encodable, Hashable, Sendable {
    var kind: FoodPreferenceKind
    var value: String
    var mealIdeaId: UUID?
    let source = "totem"

    enum CodingKeys: String, CodingKey {
        case kind, value, source
        case mealIdeaId = "meal_idea_id"
    }

    init(_ draft: FoodPreferenceDraft) {
        kind = draft.kind
        value = draft.value
        mealIdeaId = draft.mealIdeaId
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(value, forKey: .value)
        try c.encode(source, forKey: .source)
        try c.encode(mealIdeaId, forKey: .mealIdeaId)
    }
}
