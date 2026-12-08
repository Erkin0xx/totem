import Foundation

/// Lignes des tables Supabase, colonnes en snake_case (supabase/migrations/0001_init.sql).
/// Chaque ligne encode toutes ses colonnes, nulles comprises, pour qu'un aller-retour soit exact.

struct RecipeRow: Codable, Hashable, Sendable {
    struct IngredientJSON: Codable, Hashable, Sendable {
        var name: String
        var quantity: String?

        enum CodingKeys: String, CodingKey {
            case name, quantity
        }

        init(name: String, quantity: String?) {
            self.name = name
            self.quantity = quantity
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            if let text = try? c.decodeIfPresent(String.self, forKey: .quantity) {
                quantity = text
            } else if let number = try? c.decodeIfPresent(Double.self, forKey: .quantity) {
                quantity = Int(exactly: number).map(String.init) ?? String(number)
            } else {
                quantity = nil
            }
        }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(name, forKey: .name)
            try c.encode(quantity, forKey: .quantity)
        }
    }

    /// Clés en camelCase dans le JSON, comme dans la référence.
    struct StepJSON: Codable, Hashable, Sendable {
        var text: String
        var durationSec: Int?

        enum CodingKeys: String, CodingKey {
            case text, durationSec
        }

        init(text: String, durationSec: Int?) {
            self.text = text
            self.durationSec = durationSec
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            text = try c.decode(String.self, forKey: .text)
            // Absente ou null : pas de minuteur. Hors bornes ou illisible : la ligne est refusée,
            // comme le refuserait le check SQL.
            if let seconds = try c.decodeIfPresent(FlexibleDouble.self, forKey: .durationSec) {
                guard let value = Int(exactly: seconds.value.rounded()), Contract.stepDurationRange.contains(value) else {
                    throw DecodingError.dataCorruptedError(forKey: .durationSec, in: c, debugDescription: "Durée hors bornes")
                }
                durationSec = value
            } else {
                durationSec = nil
            }
        }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(text, forKey: .text)
            try c.encode(durationSec, forKey: .durationSec)
        }
    }

    var id: UUID
    var title: String
    var servings: Int
    var ingredients: [IngredientJSON]
    var steps: [StepJSON]
    var createdAt: Date
    var kcalPerServing: Int?
    var kcalTotal: Int?
    var isFavorite: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, title, servings, ingredients, steps
        case createdAt = "created_at"
        case kcalPerServing = "kcal_per_serving"
        case kcalTotal = "kcal_total"
        case isFavorite = "is_favorite"
    }

    init(_ recipe: Recipe) {
        id = recipe.id
        title = recipe.title
        servings = recipe.servings
        ingredients = recipe.ingredients.map { IngredientJSON(name: $0.name, quantity: $0.quantity) }
        steps = recipe.steps.map { StepJSON(text: $0.text, durationSec: $0.durationSec) }
        createdAt = recipe.createdAt
        kcalPerServing = recipe.kcalPerServing
        kcalTotal = recipe.kcalTotal
        isFavorite = recipe.isFavorite
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(servings, forKey: .servings)
        try c.encode(ingredients, forKey: .ingredients)
        try c.encode(steps, forKey: .steps)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(kcalPerServing, forKey: .kcalPerServing)
        try c.encode(kcalTotal, forKey: .kcalTotal)
        try c.encode(isFavorite, forKey: .isFavorite)
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        let servingsValue = try c.decodeIfPresent(FlexibleDouble.self, forKey: .servings)?.value ?? 2
        guard let servings = Int(exactly: servingsValue.rounded()) else {
            throw DecodingError.dataCorruptedError(forKey: .servings, in: c, debugDescription: "Portions illisibles")
        }
        self.servings = servings
        ingredients = try c.decodeIfPresent([IngredientJSON].self, forKey: .ingredients) ?? []
        steps = try c.decode([StepJSON].self, forKey: .steps)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        // Colonnes de 0002 : absentes (base pas encore migrée) ou illisibles, la recette reste lisible.
        kcalPerServing = SupabaseLenient.int(c, .kcalPerServing, in: RecipeCalories.perServingRange, table: "recipes")
        kcalTotal = SupabaseLenient.int(c, .kcalTotal, in: RecipeCalories.totalRange, table: "recipes")
        isFavorite = (try? c.decodeIfPresent(Bool.self, forKey: .isFavorite)) ?? false
    }

    var model: Recipe {
        Recipe(id: id,
               title: title.trimmingCharacters(in: .whitespacesAndNewlines),
               servings: min(Contract.servingsRange.upperBound, max(Contract.servingsRange.lowerBound, servings)),
               ingredients: ingredients.map { Ingredient(name: $0.name.trimmingCharacters(in: .whitespacesAndNewlines),
                                                          quantity: $0.quantity?.trimmingCharacters(in: .whitespacesAndNewlines)) },
               steps: steps.map { RecipeStep(text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines), durationSec: $0.durationSec) },
               createdAt: createdAt,
               kcalPerServing: kcalPerServing,
               kcalTotal: kcalTotal,
               isFavorite: isFavorite)
    }
}

struct ShoppingItemRow: Codable, Hashable, Sendable {
    var id: UUID
    var label: String
    var quantity: String?
    var recipeId: UUID?
    var checked: Bool
    var createdAt: Date
    /// Colonne ajoutée par 0003_partage.sql : absente avant la migration, lue comme nil.
    var author: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, label, quantity, checked, author
        case recipeId = "recipe_id"
        case createdAt = "created_at"
    }

    init(_ item: ShoppingItem) {
        id = item.id
        label = item.label
        quantity = item.quantity
        recipeId = item.recipeId
        checked = item.checked
        createdAt = item.createdAt
        author = item.author
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        label = try c.decode(String.self, forKey: .label)
        quantity = try c.decodeIfPresent(String.self, forKey: .quantity)
        recipeId = try c.decodeIfPresent(UUID.self, forKey: .recipeId)
        checked = try c.decodeIfPresent(Bool.self, forKey: .checked) ?? false
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        author = try c.decodeIfPresent(String.self, forKey: .author)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(label, forKey: .label)
        try c.encode(quantity, forKey: .quantity)
        try c.encode(recipeId, forKey: .recipeId)
        try c.encode(checked, forKey: .checked)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(author, forKey: .author)
    }

    var model: ShoppingItem {
        ShoppingItem(id: id, label: label.trimmingCharacters(in: .whitespacesAndNewlines),
                     quantity: quantity?.nonEmptyTrimmed, recipeId: recipeId, checked: checked, createdAt: createdAt,
                     author: author?.nonEmptyTrimmed)
    }
}

struct MessageRow: Codable, Hashable, Sendable {
    var id: UUID
    var text: String
    var author: String?
    /// Texte brut : une date illisible ne doit pas faire perdre la ligne, seulement la cacher.
    var showFrom: String?
    var expiresAt: String?
    var createdAt: Date

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, text, author
        case showFrom = "show_from"
        case expiresAt = "expires_at"
        case createdAt = "created_at"
    }

    init(_ message: Message) {
        id = message.id
        text = message.text
        author = message.author
        showFrom = message.showFrom.map(SupabaseDate.format)
        expiresAt = message.expiresAt.map(SupabaseDate.format)
        createdAt = message.createdAt
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        author = try c.decodeIfPresent(String.self, forKey: .author)
        showFrom = try c.decodeIfPresent(String.self, forKey: .showFrom)
        expiresAt = try c.decodeIfPresent(String.self, forKey: .expiresAt)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(text, forKey: .text)
        try c.encode(author, forKey: .author)
        try c.encode(showFrom, forKey: .showFrom)
        try c.encode(expiresAt, forKey: .expiresAt)
        try c.encode(createdAt, forKey: .createdAt)
    }

    var model: Message {
        func date(_ text: String?) -> Date? {
            guard let text else { return nil }
            if let date = SupabaseDate.parse(text) { return date }
            Log.supabase.error("Message \(id.uuidString, privacy: .public) : date illisible, message caché")
            return .distantFuture
        }
        let expires = date(expiresAt)
        // Une fin illisible cache le message : on la ramène au passé.
        return Message(id: id, text: text.trimmingCharacters(in: .whitespacesAndNewlines), author: author?.nonEmptyTrimmed,
                       showFrom: date(showFrom), expiresAt: expires == .distantFuture ? .distantPast : expires,
                       createdAt: createdAt)
    }
}

struct CommandRow: Codable, Hashable, Sendable {
    var id: UUID
    var action: String
    var params: [String: JSONValue]
    var status: CommandStatus
    var result: String?
    var source: String
    var createdAt: Date

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, action, params, status, result, source
        case createdAt = "created_at"
    }

    init(_ command: RemoteCommand) {
        id = command.id
        action = command.action
        params = command.params
        status = command.status
        result = command.result
        source = command.source
        createdAt = command.createdAt
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        action = try c.decode(String.self, forKey: .action)
        params = try c.decodeIfPresent([String: JSONValue].self, forKey: .params) ?? [:]
        status = try c.decode(CommandStatus.self, forKey: .status)
        result = try c.decodeIfPresent(String.self, forKey: .result)
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "claude"
        createdAt = try c.decode(Date.self, forKey: .createdAt)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(action, forKey: .action)
        try c.encode(params, forKey: .params)
        try c.encode(status, forKey: .status)
        try c.encode(result, forKey: .result)
        try c.encode(source, forKey: .source)
        try c.encode(createdAt, forKey: .createdAt)
    }

    var model: RemoteCommand {
        RemoteCommand(id: id, action: action, params: params, status: status, result: result, source: source, createdAt: createdAt)
    }
}

struct PresenceEventRow: Codable, Hashable, Sendable {
    var id: UUID
    var kind: PresenceKind
    var source: PresenceSource
    var createdAt: Date

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, kind, source
        case createdAt = "created_at"
    }

    init(_ event: PresenceEvent) {
        id = event.id
        kind = event.kind
        source = event.source
        createdAt = event.createdAt
    }

    var model: PresenceEvent {
        PresenceEvent(id: id, kind: kind, source: source, createdAt: createdAt)
    }
}

// MARK: Charges utiles d'écriture

/// Insertion d'un article : ni id ni date, posés par la base. Toutes les clés sont envoyées,
/// car PostgREST exige les mêmes clés pour chaque objet d'une insertion groupée.
struct ShoppingItemInsert: Encodable, Hashable, Sendable {
    var label: String
    var quantity: String?
    var recipeId: UUID?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case label, quantity
        case recipeId = "recipe_id"
    }

    init(label: String, quantity: String?, recipeId: UUID?) {
        self.label = label
        self.quantity = quantity
        self.recipeId = recipeId
    }

    init(_ draft: ShoppingDraft) {
        self.init(label: draft.label, quantity: draft.quantity, recipeId: draft.recipeId)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(label, forKey: .label)
        try c.encode(quantity, forKey: .quantity)
        try c.encode(recipeId, forKey: .recipeId)
    }
}

/// Modification partielle : seules les clés renseignées partent ; `quantity: .some(nil)` envoie
/// `"quantity": null` pour effacer la quantité.
struct ShoppingItemPatch: Encodable, Hashable, Sendable {
    var label: String?
    var quantity: String??
    var checked: Bool?

    enum CodingKeys: String, CodingKey {
        case label, quantity, checked
    }

    init(label: String? = nil, quantity: String?? = nil, checked: Bool? = nil) {
        self.label = label
        self.quantity = quantity
        self.checked = checked
    }

    var isEmpty: Bool { label == nil && quantity == nil && checked == nil }

    /// Applique les contrats ; une modification vide est refusée.
    func validated() throws -> ShoppingItemPatch {
        guard !isEmpty else { throw ContractError.nothingToChange }
        var clean = self
        if let label { clean.label = try Contract.text(label, max: Contract.labelMax, field: "libellé") }
        if case .some(.some(let value)) = quantity {
            let trimmed = try Contract.optionalText(value, max: Contract.quantityMax, field: "quantité")
            clean.quantity = .some(trimmed?.isEmpty == true ? nil : trimmed)
        }
        return clean
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(label, forKey: .label)
        if let quantity {
            if let value = quantity { try c.encode(value, forKey: .quantity) } else { try c.encodeNil(forKey: .quantity) }
        }
        try c.encodeIfPresent(checked, forKey: .checked)
    }

    func applied(to item: ShoppingItem) -> ShoppingItem {
        var copy = item
        if let label { copy.label = label }
        if let quantity { copy.quantity = quantity }
        if let checked { copy.checked = checked }
        return copy
    }
}

/// Demande de Totem à Claude : seules l'action, les paramètres et la source partent, le reste est
/// posé par la base (trigger `commands_before_insert`).
struct ClaudeRequestInsert: Encodable, Hashable, Sendable {
    var action: String
    var params: [String: JSONValue]
    let source = ClaudeRequest.source

    enum CodingKeys: String, CodingKey {
        case action, params, source
    }
}

/// Fin d'une commande : statut et résultat, `result` nul envoyé explicitement.
struct CommandCompletion: Encodable, Hashable, Sendable {
    var status: CommandStatus
    var result: String?

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(status, forKey: .status)
        try c.encode(result.map { String($0.prefix(2000)) }, forKey: .result)
    }

    private enum Keys: String, CodingKey {
        case status, result
    }
}

// MARK: Lecture tolérante

/// Lit une liste de lignes en ignorant, et en journalisant, celles qui ne se décodent pas :
/// une recette au JSON invalide ne doit pas vider la page.
enum SupabaseRowDecoding {
    static func decodeList<Row: Decodable>(_ type: Row.Type, from data: Data, table: String) throws -> [Row] {
        let entries = try JSONDecoder.supabaseRows.decode([Failable<Row>].self, from: data)
        var rows: [Row] = []
        for (index, entry) in entries.enumerated() {
            switch entry.result {
            case .success(let row): rows.append(row)
            case .failure(let error):
                Log.supabase.error("Ligne \(index) de \(table, privacy: .public) ignorée : \(String(describing: error), privacy: .public)")
            }
        }
        return rows
    }

    static func decode<Row: Decodable>(_ type: Row.Type, from data: Data) throws -> Row {
        try JSONDecoder.supabaseRows.decode(Row.self, from: data)
    }

    private struct Failable<Wrapped: Decodable>: Decodable {
        let result: Result<Wrapped, any Error>

        init(from decoder: any Decoder) throws {
            result = Result { try Wrapped(from: decoder) }
        }
    }
}
