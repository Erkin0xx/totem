import Foundation

/// Visible à partir de `showFrom` (borne incluse), caché dès `expiresAt` (borne exclue).
/// Une date illisible est remplacée à la lecture par une borne qui cache le message (voir `MessageRow`).
func isMessageVisible(_ message: Message, at now: Date) -> Bool {
    if let showFrom = message.showFrom, now < showFrom { return false }
    if let expiresAt = message.expiresAt, now >= expiresAt { return false }
    return true
}

/// `createdAt` décroissant ; à égalité, le dernier ajouté d'abord. L'entrée n'est pas modifiée.
func newestFirst<Item>(_ items: [Item], by createdAt: (Item) -> Date) -> [Item] {
    items.enumerated()
        .sorted { lhs, rhs in
            let left = createdAt(lhs.element), right = createdAt(rhs.element)
            return left != right ? left > right : lhs.offset > rhs.offset
        }
        .map(\.element)
}

/// `createdAt` croissant ; à égalité, l'ordre d'ajout est conservé.
func oldestFirst<Item>(_ items: [Item], by createdAt: (Item) -> Date) -> [Item] {
    items.enumerated()
        .sorted { lhs, rhs in
            let left = createdAt(lhs.element), right = createdAt(rhs.element)
            return left != right ? left < right : lhs.offset < rhs.offset
        }
        .map(\.element)
}

/// Messages à afficher maintenant, du plus récent au plus ancien.
func visibleMessages(_ messages: [Message], at now: Date) -> [Message] {
    newestFirst(messages.filter { isMessageVisible($0, at: now) }, by: \.createdAt)
}

// MARK: Liste de courses

/// Article à créer, avant que la base ne lui donne un id et une date.
struct ShoppingDraft: Hashable, Sendable {
    var label: String
    var quantity: String?
    var recipeId: UUID?
}

struct ShoppingListPlan: Equatable, Sendable {
    var additions: [ShoppingDraft]
    /// Ingrédients déjà présents, non cochés, dans la liste : rien n'est ajouté pour eux.
    var alreadyListed: [String]

    var summary: String {
        switch (additions.count, alreadyListed.count) {
        case (0, 0): "Aucun ingrédient à ajouter."
        case (0, _): "Tout est déjà dans la liste."
        case (let added, 0): added == 1 ? "1 article ajouté." : "\(added) articles ajoutés."
        case (let added, let skipped):
            (added == 1 ? "1 article ajouté" : "\(added) articles ajoutés")
                + (skipped == 1 ? ", 1 déjà dans la liste." : ", \(skipped) déjà dans la liste.")
        }
    }
}

/// Liste de courses générée depuis une recette (règle Totem, absente de la référence).
///
/// - Un ingrédient dont le libellé normalisé (`matchKey` : sans casse ni accents) figure déjà
///   parmi les articles non cochés n'est pas ajouté : l'article existant n'est pas modifié.
///   Un article coché compte comme acheté : l'ingrédient est ajouté de nouveau.
/// - Un ingrédient répété dans la recette donne un seul article ; ses quantités, gardées en
///   texte, sont mises bout à bout (« 30 g + 20 g »). Aucune arithmétique en V1.
/// - Quantité vide : nil ; trop longue (plus de 60 caractères) : tronquée.
enum ShoppingListBuilder {
    static func plan(for recipe: Recipe, existing: [ShoppingItem]) -> ShoppingListPlan {
        plan(ingredients: recipe.ingredients, recipeId: recipe.id, existing: existing)
    }

    /// Même règle pour des ingrédients sans recette enregistrée (idée repas acceptée).
    static func plan(ingredients: [Ingredient], recipeId: UUID?, existing: [ShoppingItem]) -> ShoppingListPlan {
        let listedKeys = Set(existing.filter { !$0.checked }.map(\.label.matchKey))
        var additions: [ShoppingDraft] = []
        var alreadyListed: [String] = []
        var positions: [String: Int] = [:]

        for ingredient in ingredients {
            guard let name = ingredient.name.nonEmptyTrimmed else { continue }
            let label = String(name.prefix(Contract.labelMax))
            let key = label.matchKey
            let quantity = ingredient.quantity?.nonEmptyTrimmed.map { String($0.prefix(Contract.quantityMax)) }

            if listedKeys.contains(key) {
                if !alreadyListed.contains(where: { $0.matchKey == key }) { alreadyListed.append(label) }
                continue
            }
            if let index = positions[key] {
                additions[index].quantity = joined(additions[index].quantity, quantity)
                continue
            }
            positions[key] = additions.count
            additions.append(ShoppingDraft(label: label, quantity: quantity, recipeId: recipeId))
        }
        return ShoppingListPlan(additions: additions, alreadyListed: alreadyListed)
    }

    private static func joined(_ first: String?, _ second: String?) -> String? {
        switch (first, second) {
        case (nil, nil): return nil
        case (let value?, nil), (nil, let value?): return value
        case (let a?, let b?):
            let combined = "\(a) + \(b)"
            return combined.count <= Contract.quantityMax ? combined : a
        }
    }

    /// Corps de la notification « Liste de courses » : articles non cochés, dans l'ordre d'ajout.
    static func notificationBody(_ items: [ShoppingItem]) -> String? {
        let lines = items.filter { !$0.checked }.map { item in
            if let quantity = item.quantity?.nonEmptyTrimmed { "- \(item.label) (\(quantity))" } else { "- \(item.label)" }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}

// MARK: Minuteurs

extension KitchenTimer {
    static func started(name: String, duration: TimeInterval, at now: Date, id: UUID = UUID()) -> KitchenTimer {
        KitchenTimer(id: id, name: name, duration: duration, endsAt: now.addingTimeInterval(duration), remainingWhenPaused: nil)
    }

    var isPaused: Bool { endsAt == nil }

    func paused(at now: Date) -> KitchenTimer {
        guard endsAt != nil else { return self }
        var copy = self
        copy.remainingWhenPaused = remaining(at: now)
        copy.endsAt = nil
        return copy
    }

    func resumed(at now: Date) -> KitchenTimer {
        guard endsAt == nil else { return self }
        var copy = self
        copy.endsAt = now.addingTimeInterval(remainingWhenPaused ?? duration)
        copy.remainingWhenPaused = nil
        return copy
    }

    /// Part écoulée, de 0 à 1.
    func progress(at now: Date) -> Double {
        guard duration > 0 else { return 1 }
        return min(1, max(0, 1 - remaining(at: now) / duration))
    }
}

/// Minuteur terminé ou arrêté, gardé dans l'historique local.
struct KitchenTimerRecord: Identifiable, Hashable, Sendable, Codable {
    enum Outcome: String, Codable, Sendable {
        case finished, cancelled
    }

    var id: UUID
    var name: String
    var duration: TimeInterval
    var outcome: Outcome
    var endedAt: Date
}

enum KitchenFormat {
    /// Décompte arrondi à la seconde supérieure : « 10:59 », « 1:00:00 ».
    static func countdown(_ remaining: TimeInterval) -> String {
        FrenchFormat.paris.trackTime(remaining.rounded(.up))
    }

    /// « 1 personne », « 4 personnes ». Le pluriel français commence à 2. Espace insécable : le nombre ne se
    /// sépare jamais de son nom en fin de ligne.
    static func count(_ value: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(value)\u{00A0}\(abs(value) >= 2 ? (plural ?? singular + "s") : singular)"
    }

    /// « 45 s », « 11 min », « 1 h », « 1 h 30 », en espaces insécables : « 1 » et « h » ne se séparent pas.
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(exactly: seconds.rounded()) ?? 0
        if total < 60 { return "\(total)\u{00A0}s" }
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours == 0 { return "\(minutes)\u{00A0}min" }
        return minutes == 0 ? "\(hours)\u{00A0}h" : "\(hours)\u{00A0}h\u{00A0}\(String(format: "%02d", minutes))"
    }
}
