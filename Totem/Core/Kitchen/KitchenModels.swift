import Foundation

struct Ingredient: Hashable, Sendable, Codable {
    var name: String
    var quantity: String?
}

struct RecipeStep: Hashable, Sendable, Codable {
    var text: String
    var durationSec: Int?
}

struct Recipe: Identifiable, Hashable, Sendable, Codable {
    var id: UUID
    var title: String
    var servings: Int
    var ingredients: [Ingredient]
    var steps: [RecipeStep]
    var createdAt: Date
    /// Calories fournies par Claude, facultatives (`RecipeCalories` complète l'une par l'autre).
    var kcalPerServing: Int?
    var kcalTotal: Int?
    var isFavorite = false
}

struct ShoppingItem: Identifiable, Hashable, Sendable, Codable {
    var id: UUID
    var label: String
    var quantity: String?
    var recipeId: UUID?
    var checked: Bool
    var createdAt: Date
    /// Nom affiché du jeton qui l'a ajouté depuis un raccourci iPhone ; nil s'il vient de Totem.
    var author: String? = nil
}

/// Mot affiché sur Totem, avec une fenêtre de visibilité optionnelle.
struct Message: Identifiable, Hashable, Sendable, Codable {
    var id: UUID
    var text: String
    var author: String?
    var showFrom: Date?
    var expiresAt: Date?
    var createdAt: Date
}

struct TimerPreset: Identifiable, Hashable, Sendable, Codable {
    var id: UUID = UUID()
    var name: String
    var duration: TimeInterval
}

struct KitchenTimer: Identifiable, Hashable, Sendable, Codable {
    var id: UUID
    var name: String
    var duration: TimeInterval
    /// Nil quand le minuteur est en pause.
    var endsAt: Date?
    var remainingWhenPaused: TimeInterval?

    func remaining(at now: Date) -> TimeInterval {
        if let endsAt { return max(0, endsAt.timeIntervalSince(now)) }
        return remainingWhenPaused ?? duration
    }

    func isFinished(at now: Date) -> Bool {
        endsAt.map { $0 <= now } ?? false
    }
}

struct KitchenSettings: Codable, Equatable, Sendable {
    var timerPresets: [TimerPreset] = KitchenSettings.defaultPresets

    static let defaultPresets = [
        TimerPreset(name: "Riz", duration: 11 * 60),
        TimerPreset(name: "Pâtes", duration: 9 * 60),
        TimerPreset(name: "Poulet", duration: 25 * 60),
        TimerPreset(name: "Œufs mollets", duration: 6 * 60),
    ]

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        timerPresets = c.value(.timerPresets, default: KitchenSettings.defaultPresets)
    }
}
