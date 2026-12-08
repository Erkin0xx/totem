import Foundation

extension String {
    /// Clé de comparaison souple : sans casse, sans accents, sans espaces autour, espaces internes
    /// réduits à un seul. Même règle côté base pour les courses (`private.shopping_match_key`).
    var matchKey: String {
        split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
    }

    /// Texte nettoyé, nil s'il est vide.
    var nonEmptyTrimmed: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
