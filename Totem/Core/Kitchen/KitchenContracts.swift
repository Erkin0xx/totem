import Foundation

enum ContractError: LocalizedError, Equatable {
    case invalid(String)
    case recipeNotFound
    case itemNotFound
    case nothingToChange
    case storageUnavailable

    var errorDescription: String? {
        switch self {
        case .invalid(let field): "Données invalides : \(field)."
        case .recipeNotFound: "Recette liée introuvable."
        case .itemNotFound: "Article introuvable."
        case .nothingToChange: "Aucun changement demandé."
        case .storageUnavailable: "Stockage indisponible."
        }
    }
}

/// Contrats des données échangées avec Supabase (docs/spec/contrats-regles.md §1).
enum Contract {
    static let titleMax = 160
    static let labelMax = 160
    static let quantityMax = 60
    static let stepTextMax = 2000
    static let messageMax = 500
    static let authorMax = 60
    static let servingsRange = 1...50
    static let ingredientsMax = 100
    static let stepsRange = 1...60
    static let stepDurationRange = 1...86_400

    /// Text(n) : espaces retirés aux deux bouts, puis 1 à n caractères.
    static func text(_ value: String, max: Int, field: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= max else { throw ContractError.invalid(field) }
        return trimmed
    }

    /// Texte libre facultatif : nettoyé, au plus `max` caractères ; nil reste nil, `""` accepté.
    static func optionalText(_ value: String?, max: Int, field: String) throws -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= max else { throw ContractError.invalid(field) }
        return trimmed
    }

    static func recipe(_ recipe: Recipe) throws -> Recipe {
        var clean = recipe
        clean.title = try text(recipe.title, max: titleMax, field: "titre")
        guard servingsRange.contains(recipe.servings) else { throw ContractError.invalid("portions") }
        guard recipe.ingredients.count <= ingredientsMax else { throw ContractError.invalid("ingrédients") }
        guard stepsRange.contains(recipe.steps.count) else { throw ContractError.invalid("étapes") }
        clean.ingredients = try recipe.ingredients.map { ingredient in
            Ingredient(name: try text(ingredient.name, max: titleMax, field: "ingrédient"),
                       quantity: try optionalText(ingredient.quantity, max: quantityMax, field: "quantité"))
        }
        clean.steps = try recipe.steps.map { step in
            if let duration = step.durationSec, !stepDurationRange.contains(duration) {
                throw ContractError.invalid("durée d'étape")
            }
            return RecipeStep(text: try text(step.text, max: stepTextMax, field: "étape"), durationSec: step.durationSec)
        }
        return clean
    }

    /// Article saisi à la main : libellé obligatoire, quantité vide ramenée à nil.
    static func shoppingInput(label: String, quantity: String?) throws -> (label: String, quantity: String?) {
        let cleanLabel = try text(label, max: labelMax, field: "libellé")
        let cleanQuantity = try optionalText(quantity, max: quantityMax, field: "quantité")
        return (cleanLabel, cleanQuantity?.isEmpty == true ? nil : cleanQuantity)
    }

    static func message(text value: String, author: String?) throws -> (text: String, author: String?) {
        (try text(value, max: messageMax, field: "message"), try optionalText(author, max: authorMax, field: "auteur"))
    }

    /// Date d'un message à l'écriture : nil reste nil, fuseau obligatoire, convertie en instant.
    static func messageDate(_ value: String?) throws -> Date? {
        guard let value else { return nil }
        guard let date = SupabaseDate.parse(value, requireTimeZone: true) else { throw ContractError.invalid("date") }
        return date
    }
}
