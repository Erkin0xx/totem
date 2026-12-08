import Foundation

// MARK: Calories des recettes

/// Calories d'une recette, complétées l'une par l'autre avec le nombre de portions.
struct RecipeCalories: Equatable, Sendable {
    static let perServingRange = 1...5000
    static let totalRange = 1...50_000

    var perServing: Int
    var total: Int

    /// Nil si Claude n'a rien indiqué. Les deux valeurs fournies sont gardées telles quelles,
    /// même si elles ne concordent pas : Totem n'invente pas de correction.
    static func resolve(perServing: Int?, total: Int?, servings: Int) -> RecipeCalories? {
        let portions = max(1, servings)
        switch (perServing, total) {
        case (let serving?, let total?): return RecipeCalories(perServing: serving, total: total)
        case (let serving?, nil): return RecipeCalories(perServing: serving, total: serving * portions)
        case (nil, let total?): return RecipeCalories(perServing: Int(jsRound(Double(total) / Double(portions))), total: total)
        case (nil, nil): return nil
        }
    }

    /// « 520 kcal par portion · 2 080 kcal au total ».
    var text: String {
        "\(perServingText) · \(totalText)"
    }

    /// « 520 kcal par portion », pour une colonne étroite où les deux moitiés vont chacune sur sa ligne.
    var perServingText: String { "\(NutritionFormat.kcal(perServing)) par portion" }

    /// « 2 080 kcal au total ».
    var totalText: String { "\(NutritionFormat.kcal(total)) au total" }
}

extension Recipe {
    var calories: RecipeCalories? {
        RecipeCalories.resolve(perServing: kcalPerServing, total: kcalTotal, servings: servings)
    }
}

enum NutritionFormat {
    /// Entier groupé à la française, espace fine insécable : « 12 480 ».
    static func grouped(_ value: Int) -> String {
        let digits = String(abs(value))
        var groups: [Substring] = []
        var end = digits.endIndex
        while end > digits.startIndex {
            let start = digits.index(end, offsetBy: -3, limitedBy: digits.startIndex) ?? digits.startIndex
            groups.insert(digits[start..<end], at: 0)
            end = start
        }
        return (value < 0 ? "-" : "") + groups.joined(separator: "\u{202F}")
    }

    /// « 2 080 kcal », espace insécable avant l'unité.
    static func kcal(_ value: Int) -> String {
        "\(grouped(value))\u{00A0}kcal"
    }
}

// MARK: Liste des recettes

enum RecipeFilter: String, CaseIterable, Sendable, Identifiable {
    case all, favorites, ideas

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "Toutes"
        case .favorites: "Favorites"
        case .ideas: "Idées repas"
        }
    }
}

enum RecipeListRules {
    /// Les 100 plus récentes et toutes les favorites, sans doublon, de la plus récente à la plus ancienne :
    /// une favorite ancienne ne sort jamais de la liste.
    static func merged(recent: [Recipe], favorites: [Recipe]) -> [Recipe] {
        var seen = Set<Recipe.ID>()
        let unique = (recent + favorites).filter { seen.insert($0.id).inserted }
        return newestFirst(unique, by: \.createdAt)
    }

    static func filtered(_ recipes: [Recipe], _ filter: RecipeFilter) -> [Recipe] {
        switch filter {
        case .all, .ideas: recipes
        case .favorites: recipes.filter(\.isFavorite)
        }
    }
}

// MARK: Idées repas

enum MealIdeaStatus: String, Codable, Sendable {
    case proposed, accepted, rejected

    var label: String {
        switch self {
        case .proposed: "Proposée"
        case .accepted: "Acceptée"
        case .rejected: "Refusée"
        }
    }
}

/// Proposition de Claude (table `meal_ideas`).
struct MealIdea: Identifiable, Hashable, Sendable {
    var id: UUID
    var title: String
    var description: String?
    var servings: Int
    var ingredients: [Ingredient]
    /// Vide si Claude n'a pas encore écrit la recette : elle ne peut pas être créée à l'acceptation.
    var steps: [RecipeStep]
    var kcalPerServing: Int?
    var status: MealIdeaStatus
    var rejectionReason: String?
    var recipeId: UUID?
    var respondedAt: Date?
    var createdAt: Date

    var canCreateRecipe: Bool { !steps.isEmpty }
}

enum FoodPreferenceKind: String, Codable, Sendable, CaseIterable {
    case like, dislike, diet, note

    var label: String {
        switch self {
        case .like: "Aime"
        case .dislike: "N'aime pas"
        case .diet: "Régime"
        case .note: "Note"
        }
    }
}

/// Goût, dégoût, régime ou note (table `food_preferences`), lus par Claude avant de proposer.
struct FoodPreference: Identifiable, Hashable, Sendable {
    var id: UUID
    var kind: FoodPreferenceKind
    var value: String
    var source: String
    var mealIdeaId: UUID?
    var createdAt: Date
}

struct FoodPreferenceDraft: Hashable, Sendable {
    var kind: FoodPreferenceKind
    var value: String
    var mealIdeaId: UUID?
}

/// Raisons de refus proposées en un toucher.
enum MealRejectionChoice: String, CaseIterable, Sendable, Identifiable {
    case notNow, alreadyEaten, tooLong, tooHeavy, dislikeDish, dislikeIngredient

    var id: String { rawValue }

    var label: String {
        switch self {
        case .notNow: "Pas envie en ce moment"
        case .alreadyEaten: "Déjà mangé récemment"
        case .tooLong: "Trop long à préparer"
        case .tooHeavy: "Trop calorique"
        case .dislikeDish: "Je n'aime pas ce plat"
        case .dislikeIngredient: "Un ingrédient ne me plaît pas"
        }
    }
}

enum MealIdeaError: LocalizedError, Equatable {
    case notFound
    case alreadyAnswered
    case missingIngredient

    var errorDescription: String? {
        switch self {
        case .notFound: "Idée repas introuvable."
        case .alreadyAnswered: "Cette idée a déjà reçu une réponse."
        case .missingIngredient: "Choisir l'ingrédient qui ne plaît pas."
        }
    }
}

struct MealAcceptancePlan: Equatable, Sendable {
    /// Recette à créer, avec l'id choisi par Totem pour y rattacher les courses.
    var recipe: Recipe?
    var recipeId: UUID?
    var shopping: ShoppingListPlan

    var summary: String {
        (recipe == nil ? "Idée acceptée. " : "Idée acceptée, recette ajoutée. ") + shopping.summary
    }
}

struct MealRejectionPlan: Equatable, Sendable {
    /// Texte rangé dans `meal_ideas.rejection_reason`.
    var reason: String?
    /// Préférence à ajouter, nil si la raison est passagère ou déjà connue.
    var preference: FoodPreferenceDraft?
}

enum MealIdeaRules {
    static let reasonMax = 300
    static let preferenceMax = 200
    static let answeredShown = 10

    /// Idées en attente (les plus récentes d'abord), puis les dernières réponses.
    static func ordered(_ ideas: [MealIdea]) -> [MealIdea] {
        let pending = newestFirst(ideas.filter { $0.status == .proposed }, by: \.createdAt)
        let answered = newestFirst(ideas.filter { $0.status != .proposed }, by: { $0.respondedAt ?? $0.createdAt })
        return pending + answered.prefix(answeredShown)
    }

    static func pendingCount(_ ideas: [MealIdea]) -> Int {
        ideas.filter { $0.status == .proposed }.count
    }

    /// Accepter : les ingrédients rejoignent la liste de courses (règle de dédoublonnage de
    /// `ShoppingListBuilder`), et la recette est créée si on le demande et que Claude a donné les étapes.
    ///
    /// La recette créée prend l'id de l'idée (tables différentes, aucun conflit) : une acceptation
    /// interrompue puis relancée retrouve la recette déjà écrite au lieu d'en créer une seconde.
    static func acceptance(of idea: MealIdea, createRecipe: Bool, existing: [ShoppingItem],
                           existingRecipeIds: Set<Recipe.ID>, now: Date) throws -> MealAcceptancePlan {
        guard idea.status == .proposed else { throw MealIdeaError.alreadyAnswered }
        var recipe: Recipe?
        var recipeId = idea.recipeId
        if createRecipe, idea.canCreateRecipe, recipeId == nil {
            if existingRecipeIds.contains(idea.id) {
                recipeId = idea.id
            } else {
                recipe = try Contract.recipe(Recipe(id: idea.id, title: idea.title, servings: idea.servings,
                                                    ingredients: idea.ingredients, steps: idea.steps, createdAt: now,
                                                    kcalPerServing: idea.kcalPerServing, kcalTotal: nil))
                recipeId = idea.id
            }
        }
        let shopping = ShoppingListBuilder.plan(ingredients: idea.ingredients, recipeId: recipeId, existing: existing)
        return MealAcceptancePlan(recipe: recipe, recipeId: recipeId, shopping: shopping)
    }

    /// Refuser : la raison, facultative, est gardée sur l'idée ; celles qui disent un goût durable
    /// deviennent une préférence, sauf si elle est déjà connue (sans casse ni accents).
    static func rejection(of idea: MealIdea, choice: MealRejectionChoice?, ingredient: String?,
                          existing: [FoodPreference]) throws -> MealRejectionPlan {
        guard idea.status == .proposed else { throw MealIdeaError.alreadyAnswered }
        guard let choice else { return MealRejectionPlan(reason: nil, preference: nil) }

        let reason: String
        let preference: (FoodPreferenceKind, String)?
        switch choice {
        case .notNow, .alreadyEaten:
            reason = choice.label
            preference = nil
        case .tooLong:
            reason = choice.label
            preference = (.note, "Plats rapides à préparer de préférence")
        case .tooHeavy:
            reason = choice.label
            preference = (.note, "Plats plus légers de préférence")
        case .dislikeDish:
            reason = choice.label
            preference = (.dislike, idea.title)
        case .dislikeIngredient:
            guard let name = ingredient?.nonEmptyTrimmed else { throw MealIdeaError.missingIngredient }
            reason = "Je n'aime pas un ingrédient (\(name))"
            preference = (.dislike, name)
        }

        let draft = preference.map { kind, value in
            FoodPreferenceDraft(kind: kind, value: String(value.prefix(preferenceMax)), mealIdeaId: idea.id)
        }
        let isKnown = draft.map { draft in
            existing.contains { $0.kind == draft.kind && $0.value.matchKey == draft.value.matchKey }
        } ?? false
        return MealRejectionPlan(reason: String(reason.prefix(reasonMax)), preference: isKnown ? nil : draft)
    }
}
