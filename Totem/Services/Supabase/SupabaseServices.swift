import Foundation

@MainActor
protocol SupabaseAuthService: TotemService {
    var state: AuthState { get }

    func start() async
    func signIn(email: String, password: String) async
    func signOut() async
}

@MainActor
protocol RecipesService: TotemService {
    /// Du plus récent au plus ancien.
    var recipes: [Recipe] { get }
    /// Dans l'ordre d'ajout.
    var shoppingItems: [ShoppingItem] { get }

    func start() async
    func stop()
    func refresh() async
    func generateShoppingList(from recipe: Recipe) async throws
    func addShoppingItem(label: String, quantity: String?) async throws
    func setChecked(_ id: ShoppingItem.ID, _ checked: Bool) async throws
    func deleteShoppingItem(_ id: ShoppingItem.ID) async throws
    func clearCheckedItems() async throws

    // Santé et repas (migration 0002)
    /// Idées proposées par Claude, en attente puis récentes (`MealIdeaRules.ordered`).
    var mealIdeas: [MealIdea] { get }
    var foodPreferences: [FoodPreference] { get }
    func setFavorite(_ id: Recipe.ID, _ isFavorite: Bool) async throws
    /// Renvoie le résumé à afficher (« Idée acceptée, recette ajoutée. 3 articles ajoutés. »).
    @discardableResult
    func acceptMealIdea(_ id: MealIdea.ID, createRecipe: Bool) async throws -> String
    func rejectMealIdea(_ id: MealIdea.ID, choice: MealRejectionChoice?, ingredient: String?) async throws
}

@MainActor
protocol MessagesService: TotemService {
    /// Messages visibles à l'instant présent, du plus récent au plus ancien.
    var visibleMessages: [Message] { get }

    func start() async
    func stop()
    func refresh() async
}

@MainActor
protocol CommandsService: TotemService {
    /// Commandes récentes, pour l'écran d'état.
    var recentCommands: [RemoteCommand] { get }

    func start() async
    func stop()
    /// Commandes `pending` reçues (au démarrage, à la reconnexion, puis en temps réel).
    func pendingCommands() -> AsyncStream<RemoteCommand>
    func complete(_ id: RemoteCommand.ID, status: CommandStatus, result: String?) async throws
    /// Écrit une demande adressée à Claude (action `claude.*`, source `totem`) ; renvoie son id.
    func requestFromClaude(action: String, params: [String: JSONValue]) async throws -> RemoteCommand.ID
    /// Relit une commande par son id, pour suivre la réponse de Claude à une demande.
    func fetchCommand(_ id: RemoteCommand.ID) async -> RemoteCommand?
}

extension CommandsService {
    /// Défauts du lot Partage, pour ne pas casser les implémentations écrites ailleurs.
    func requestFromClaude(action: String, params: [String: JSONValue]) async throws -> RemoteCommand.ID {
        throw SupabaseServiceError.notConfigured
    }

    func fetchCommand(_ id: RemoteCommand.ID) async -> RemoteCommand? {
        recentCommands.first { $0.id == id }
    }
}

@MainActor
protocol PresenceService: TotemService {
    var state: PresenceState { get }
    var lastEvent: PresenceEvent? { get }
    var recentEvents: [PresenceEvent] { get }

    func start() async
    func stop()
    func transitions() -> AsyncStream<PresenceTransition>
}

extension PresenceService {
    /// Derniers événements, les plus récents d'abord. Requis ajouté par le lot Supabase et cuisine,
    /// avec ce défaut pour ne pas casser les implémentations écrites ailleurs.
    var recentEvents: [PresenceEvent] { lastEvent.map { [$0] } ?? [] }
}

/// Seule la démo sait simuler une arrivée ou un départ (bouton dans les Réglages).
@MainActor
protocol PresenceSimulating {
    func simulate(_ kind: PresenceKind) async
}

/// Les services adossés à Supabase partagent un client : ils sont fabriqués ensemble.
@MainActor
struct SupabaseServices {
    var auth: any SupabaseAuthService
    var recipes: any RecipesService
    var messages: any MessagesService
    var commands: any CommandsService
    var presence: any PresenceService
    var reports: any ReportsSupabaseService
    var wakeAlarms: any WakeAlarmsService
}
