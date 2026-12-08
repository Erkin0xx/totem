import Foundation

/// Compteurs de la liste de courses, sur la carte de la page Recettes et sur l'écran plein écran.
enum ShoppingListSummary {
    static func remainingCount(_ items: [ShoppingItem]) -> Int {
        items.filter { !$0.checked }.count
    }

    /// « 3 à acheter », ou « Rien à acheter ».
    static func remainingText(_ items: [ShoppingItem]) -> String {
        let remaining = remainingCount(items)
        return remaining == 0 ? "Rien à acheter" : "\(remaining) à acheter"
    }

    /// « 1 coché », « 2 cochés » ; nil sans article coché.
    static func checkedText(_ items: [ShoppingItem]) -> String? {
        let checked = items.filter(\.checked).count
        guard checked > 0 else { return nil }
        return checked == 1 ? "1 coché" : "\(checked) cochés"
    }

    /// Étiquettes d'un article : la recette d'où il vient, puis qui l'a ajouté depuis l'iPhone.
    static func tags(_ item: ShoppingItem, recipeTitle: String?) -> [String] {
        [recipeTitle?.nonEmptyTrimmed, item.author?.nonEmptyTrimmed.map { "par \($0)" }].compactMap { $0 }
    }
}
