import Foundation

/// Mots et courses arrivés d'ailleurs (raccourcis iPhone de sa copine, Claude).
enum SharingRules {
    /// Un mot reste signalé « Nouveau » sur l'accueil pendant ce temps après son arrivée.
    static let newMessageWindow: TimeInterval = 15 * 60

    /// Alerte discrète : le mot le plus récent est mis en avant tant qu'il a moins de 15 minutes.
    /// Une date de création dans le futur (horloge de l'iPad en retard) compte comme neuve.
    static func isNew(_ message: Message, at now: Date) -> Bool {
        now.timeIntervalSince(message.createdAt) < newMessageWindow
    }

    /// Ligne secondaire d'un article : « 2 L, Gratin dauphinois, par Léa ».
    static func shoppingDetail(_ item: ShoppingItem, recipeTitle: String?) -> String? {
        let parts = [item.quantity?.nonEmptyTrimmed, recipeTitle?.nonEmptyTrimmed,
                     item.author?.nonEmptyTrimmed.map { "par \($0)" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

/// Demandes que Totem adresse à Claude par la table `commands` : action en `claude.*`, source `totem`.
/// Le `CommandRunner` ne les exécute pas ; Claude y répond en passant la ligne à `done` avec `result`.
/// Une action `claude.*` d'une autre source n'est pas une demande : la liste blanche la refuse.
enum ClaudeRequest {
    static let prefix = "claude."
    static let idea = "claude.idea"
    static let source = "totem"
    /// Au-delà, le runner passe une demande restée sans réponse à `expired`.
    static let maxPendingAge: TimeInterval = 30 * 86_400

    static func isAddressedToClaude(_ command: RemoteCommand) -> Bool {
        command.source == source && command.action.hasPrefix(prefix)
    }
}
