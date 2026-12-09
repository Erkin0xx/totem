import Foundation
import Supabase

/// Santé commune des services Live : configuration, session, dernière erreur.
@MainActor
private func liveHealth(_ backend: SupabaseBackend?, lastError: String?) -> ServiceHealth {
    guard let backend else { return .notConfigured("Renseigner l'URL et la clé publishable dans Réglages, Avancé, Supabase.") }
    switch backend.authState {
    case .signedIn:
        if backend.isMissingMembership { return .degraded("Ce compte n'est pas dans la table members.") }
        if let lastError { return .degraded(lastError) }
        return .ok
    case .signingIn: return .loading
    case .failed(let message): return .unavailable(message)
    case .signedOut, .notConfigured: return .notConfigured("Se connecter dans Réglages, Avancé, Supabase.")
    }
}

@MainActor
private func signedInClient(_ backend: SupabaseBackend?) throws -> SupabaseClient {
    guard let backend else { throw SupabaseServiceError.notConfigured }
    guard backend.isSignedIn else { throw SupabaseServiceError.signedOut }
    return backend.client
}

/// Exécute une requête et traduit l'erreur en message français.
@MainActor
@discardableResult
private func request<T>(_ operation: () async throws -> T) async throws -> T {
    do {
        return try await operation()
    } catch {
        Log.supabase.error("Requête Supabase en échec : \(String(describing: error), privacy: .public)")
        throw SupabaseServiceError.failure(SupabaseServiceError.describe(error))
    }
}

// MARK: Session

@MainActor
@Observable
final class LiveSupabaseAuthService: SupabaseAuthService {
    let mode = ServiceMode.live
    @ObservationIgnored let backend: SupabaseBackend?

    init(backend: SupabaseBackend?) {
        self.backend = backend
    }

    var state: AuthState { backend?.authState ?? .notConfigured }

    var health: ServiceHealth {
        guard let backend, backend.isSignedIn else { return liveHealth(backend, lastError: nil) }
        return backend.isRealtimeConnected || backend.isMissingMembership
            ? liveHealth(backend, lastError: nil)
            : .degraded("Temps réel coupé : resynchronisation à la reconnexion.")
    }

    func start() async {
        backend?.start()
    }

    func signIn(email: String, password: String) async {
        await backend?.signIn(email: email, password: password)
    }

    func signOut() async {
        await backend?.signOut()
    }
}

// MARK: Recettes et courses

@MainActor
@Observable
final class LiveRecipesService: RecipesService, SupabaseSyncing {
    let mode = ServiceMode.live
    let tables = ["recipes", "shopping_items", "meal_ideas", "food_preferences"]
    private(set) var recipes: [Recipe] = []
    private(set) var shoppingItems: [ShoppingItem] = []
    private(set) var allMealIdeas: [MealIdea] = []
    private(set) var foodPreferences: [FoodPreference] = []
    private(set) var lastError: String?
    /// Erreur propre aux tables de 0002 : la base peut ne pas être migrée, les recettes restent.
    private(set) var mealsError: String?
    @ObservationIgnored private let backend: SupabaseBackend?
    @ObservationIgnored private let clock: any AppClock

    init(backend: SupabaseBackend?, clock: any AppClock = SystemClock()) {
        self.backend = backend
        self.clock = clock
        backend?.register(self)
    }

    var health: ServiceHealth { liveHealth(backend, lastError: lastError ?? mealsError) }
    var mealIdeas: [MealIdea] { MealIdeaRules.ordered(allMealIdeas) }

    func start() async {}

    func stop() {
        backend?.shutdown()
    }

    func refresh() async {
        await resync()
    }

    func resync() async {
        guard let client = try? signedInClient(backend) else { return }
        do {
            let recipeData = try await client.from("recipes").select().order("created_at", ascending: false).limit(100).execute().data
            // Les 500 plus récents : une liste trop longue perd ses plus vieux articles, pas les nouveaux.
            let itemData = try await client.from("shopping_items").select().order("created_at", ascending: false).limit(500).execute().data
            let recent = try SupabaseRowDecoding.decodeList(RecipeRow.self, from: recipeData, table: "recipes").map(\.model)
            // Favorites lues avant d'écrire la liste : une ancienne favorite ne disparaît pas le temps
            // de la lecture. Sans la migration 0002, celles déjà connues restent.
            let favorites = await favoriteRecipes(client) ?? recipes.filter(\.isFavorite)
            recipes = RecipeListRules.merged(recent: recent, favorites: favorites)
            shoppingItems = oldestFirst(try SupabaseRowDecoding.decodeList(ShoppingItemRow.self, from: itemData, table: "shopping_items")
                .map(\.model), by: \.createdAt)
            lastError = nil
        } catch {
            Log.supabase.error("Lecture des recettes en échec : \(String(describing: error), privacy: .public)")
            lastError = SupabaseServiceError.describe(error)
            return
        }
        await resyncMeals(client)
    }

    /// Toutes les favorites (colonne de 0002), ou nil si la lecture échoue.
    private func favoriteRecipes(_ client: SupabaseClient) async -> [Recipe]? {
        do {
            let data = try await client.from("recipes").select().eq("is_favorite", value: true)
                .order("created_at", ascending: false).limit(500).execute().data
            return try SupabaseRowDecoding.decodeList(RecipeRow.self, from: data, table: "recipes").map(\.model)
        } catch {
            Log.supabase.error("Lecture des favorites en échec : \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Idées repas et préférences (0002), lues à part : sans la migration, les recettes et les
    /// courses restent affichées.
    private func resyncMeals(_ client: SupabaseClient) async {
        do {
            let ideaData = try await client.from("meal_ideas").select().order("created_at", ascending: false).limit(50).execute().data
            // Les plus récentes d'abord : au-delà de la limite, ce sont les plus anciennes qui manquent.
            let preferenceData = try await client.from("food_preferences").select().order("created_at", ascending: false).limit(300).execute().data
            allMealIdeas = try SupabaseRowDecoding.decodeList(MealIdeaRow.self, from: ideaData, table: "meal_ideas").map(\.model)
            foodPreferences = try SupabaseRowDecoding.decodeList(FoodPreferenceRow.self, from: preferenceData, table: "food_preferences")
                .map(\.model)
            mealsError = nil
        } catch {
            Log.supabase.error("Lecture des idées repas en échec : \(String(describing: error), privacy: .public)")
            mealsError = "Idées repas indisponibles (migration 0002 appliquée ?) : \(SupabaseServiceError.describe(error))"
        }
    }

    func apply(_ change: SupabaseTableChange) {
        switch (change.table, change.kind) {
        case ("recipes", .upsert(let data)):
            guard let recipe = decode(RecipeRow.self, data)?.model else { return }
            recipes.removeAll { $0.id == recipe.id }
            recipes = newestFirst(recipes + [recipe], by: \.createdAt)
        case ("meal_ideas", .upsert(let data)):
            guard let idea = decode(MealIdeaRow.self, data)?.model else { return }
            upsertIdea(idea)
        case ("meal_ideas", .delete(let id)):
            allMealIdeas.removeAll { $0.id == id }
        case ("food_preferences", .upsert(let data)):
            guard let preference = decode(FoodPreferenceRow.self, data)?.model else { return }
            foodPreferences.removeAll { $0.id == preference.id }
            foodPreferences.append(preference)
        case ("food_preferences", .delete(let id)):
            foodPreferences.removeAll { $0.id == id }
        case ("recipes", .delete(let id)):
            recipes.removeAll { $0.id == id }
            for index in shoppingItems.indices where shoppingItems[index].recipeId == id {
                shoppingItems[index].recipeId = nil
            }
        case ("shopping_items", .upsert(let data)):
            guard let item = decode(ShoppingItemRow.self, data)?.model else { return }
            upsert([item])
        case ("shopping_items", .delete(let id)):
            shoppingItems.removeAll { $0.id == id }
        default:
            break
        }
    }

    func reset() {
        recipes = []
        shoppingItems = []
        allMealIdeas = []
        foodPreferences = []
        lastError = nil
        mealsError = nil
    }

    func setFavorite(_ id: Recipe.ID, _ isFavorite: Bool) async throws {
        let client = try signedInClient(backend)
        guard let index = recipes.firstIndex(where: { $0.id == id }) else { throw ContractError.recipeNotFound }
        let previous = recipes[index].isFavorite
        recipes[index].isFavorite = isFavorite
        do {
            try await request {
                try await client.from("recipes").update(RecipeFavoritePatch(isFavorite: isFavorite), returning: .minimal)
                    .eq("id", value: id.uuidString).execute()
            }
        } catch {
            if let current = recipes.firstIndex(where: { $0.id == id }) { recipes[current].isFavorite = previous }
            throw error
        }
    }

    /// Ordre : recette, courses, puis statut. Une coupure entre deux étapes laisse l'idée proposée ;
    /// la relancer ne double ni les courses (dédoublonnage) ni la recette (id de l'idée, insertion
    /// qui ignore un doublon).
    func acceptMealIdea(_ id: MealIdea.ID, createRecipe: Bool) async throws -> String {
        let client = try signedInClient(backend)
        guard let idea = allMealIdeas.first(where: { $0.id == id }) else { throw MealIdeaError.notFound }
        let plan = try MealIdeaRules.acceptance(of: idea, createRecipe: createRecipe, existing: shoppingItems,
                                                existingRecipeIds: Set(recipes.map(\.id)), now: clock.now)
        if let recipe = plan.recipe {
            let data = try await request {
                try await client.from("recipes")
                    .upsert(RecipeInsert(recipe: recipe), onConflict: "id", returning: .representation, ignoreDuplicates: true)
                    .execute().data
            }
            for created in try SupabaseRowDecoding.decodeList(RecipeRow.self, from: data, table: "recipes").map(\.model) {
                recipes.removeAll { $0.id == created.id }
                recipes = newestFirst(recipes + [created], by: \.createdAt)
            }
        }
        if !plan.shopping.additions.isEmpty {
            try await insert(plan.shopping.additions.map(ShoppingItemInsert.init))
        }
        try await answer(id, MealIdeaAnswer(status: .accepted, rejectionReason: nil, recipeId: plan.recipeId))
        Log.supabase.info("Idée repas acceptée, \(plan.shopping.additions.count) articles ajoutés")
        return plan.summary
    }

    func rejectMealIdea(_ id: MealIdea.ID, choice: MealRejectionChoice?, ingredient: String?) async throws {
        let client = try signedInClient(backend)
        guard let idea = allMealIdeas.first(where: { $0.id == id }) else { throw MealIdeaError.notFound }
        let plan = try MealIdeaRules.rejection(of: idea, choice: choice, ingredient: ingredient, existing: foodPreferences)
        if let preference = plan.preference {
            try await addPreference(preference, client: client)
        }
        try await answer(id, MealIdeaAnswer(status: .rejected, rejectionReason: plan.reason, recipeId: nil))
        Log.supabase.info("Idée repas refusée, raison \(choice?.rawValue ?? "aucune", privacy: .public)")
    }

    /// Préférence avant le statut : refaire le refus après une coupure ne la double pas. Une préférence
    /// déjà en base (même genre, même valeur à la casse près) est ignorée par le serveur, ou rejetée
    /// en 23505 par une base qui n'aurait pas la contrainte attendue : les deux valent un succès.
    private func addPreference(_ preference: FoodPreferenceDraft, client: SupabaseClient) async throws {
        let data: Data
        do {
            data = try await client.from("food_preferences")
                .upsert(FoodPreferenceInsert(preference), onConflict: "kind,value_key", returning: .representation, ignoreDuplicates: true)
                .execute().data
        } catch where SupabaseServiceError.isUniqueViolation(error) {
            Log.supabase.info("Préférence alimentaire déjà connue")
            return
        } catch {
            Log.supabase.error("Requête Supabase en échec : \(String(describing: error), privacy: .public)")
            throw SupabaseServiceError.failure(SupabaseServiceError.describe(error))
        }
        for row in try SupabaseRowDecoding.decodeList(FoodPreferenceRow.self, from: data, table: "food_preferences") {
            foodPreferences.removeAll { $0.id == row.id }
            foodPreferences.append(row.model)
        }
    }

    /// Ne touche qu'une idée encore proposée : une réponse venue d'ailleurs entre-temps l'emporte.
    private func answer(_ id: MealIdea.ID, _ answer: MealIdeaAnswer) async throws {
        let client = try signedInClient(backend)
        let data = try await request {
            try await client.from("meal_ideas").update(answer, returning: .representation)
                .eq("id", value: id.uuidString).eq("status", value: MealIdeaStatus.proposed.rawValue).execute().data
        }
        let rows = try SupabaseRowDecoding.decodeList(MealIdeaRow.self, from: data, table: "meal_ideas")
        guard let row = rows.first else { throw MealIdeaError.alreadyAnswered }
        upsertIdea(row.model)
    }

    private func upsertIdea(_ idea: MealIdea) {
        allMealIdeas.removeAll { $0.id == idea.id }
        allMealIdeas.append(idea)
    }

    func generateShoppingList(from recipe: Recipe) async throws {
        let plan = ShoppingListBuilder.plan(for: recipe, existing: shoppingItems)
        guard !plan.additions.isEmpty else { return }
        try await insert(plan.additions.map(ShoppingItemInsert.init))
    }

    func addShoppingItem(label: String, quantity: String?) async throws {
        let input = try Contract.shoppingInput(label: label, quantity: quantity)
        try await insert([ShoppingItemInsert(label: input.label, quantity: input.quantity, recipeId: nil)])
    }

    func setChecked(_ id: ShoppingItem.ID, _ checked: Bool) async throws {
        try await update(id, ShoppingItemPatch(checked: checked))
    }

    func deleteShoppingItem(_ id: ShoppingItem.ID) async throws {
        let client = try signedInClient(backend)
        guard let index = shoppingItems.firstIndex(where: { $0.id == id }) else { throw ContractError.itemNotFound }
        let removed = shoppingItems.remove(at: index)
        do {
            try await request { try await client.from("shopping_items").delete(returning: .minimal).eq("id", value: id.uuidString).execute() }
        } catch {
            shoppingItems.insert(removed, at: min(index, shoppingItems.count))
            throw error
        }
    }

    func clearCheckedItems() async throws {
        let client = try signedInClient(backend)
        let before = shoppingItems
        let ids = before.filter(\.checked).map(\.id.uuidString)
        guard !ids.isEmpty else { return }
        shoppingItems.removeAll(where: \.checked)
        do {
            try await request {
                try await client.from("shopping_items").delete(returning: .minimal).in("id", values: ids).execute()
            }
        } catch {
            shoppingItems = before
            throw error
        }
    }

    private func insert(_ payloads: [ShoppingItemInsert]) async throws {
        let client = try signedInClient(backend)
        let data = try await request {
            try await client.from("shopping_items").insert(payloads, returning: .representation).execute().data
        }
        upsert(try SupabaseRowDecoding.decodeList(ShoppingItemRow.self, from: data, table: "shopping_items").map(\.model))
    }

    private func update(_ id: ShoppingItem.ID, _ patch: ShoppingItemPatch) async throws {
        let client = try signedInClient(backend)
        let clean = try patch.validated()
        guard let index = shoppingItems.firstIndex(where: { $0.id == id }) else { throw ContractError.itemNotFound }
        let previous = shoppingItems[index]
        shoppingItems[index] = clean.applied(to: previous)
        do {
            try await request {
                try await client.from("shopping_items").update(clean, returning: .minimal).eq("id", value: id.uuidString).execute()
            }
        } catch {
            if let current = shoppingItems.firstIndex(where: { $0.id == id }) { shoppingItems[current] = previous }
            throw error
        }
    }

    /// Fusion par id : Realtime renvoie aussi les lignes que Totem vient d'écrire.
    private func upsert(_ items: [ShoppingItem]) {
        var merged = shoppingItems
        for item in items {
            if let index = merged.firstIndex(where: { $0.id == item.id }) { merged[index] = item } else { merged.append(item) }
        }
        shoppingItems = oldestFirst(merged, by: \.createdAt)
    }
}

// MARK: Messages

@MainActor
@Observable
final class LiveMessagesService: MessagesService, SupabaseSyncing {
    let mode = ServiceMode.live
    let tables = ["messages"]
    private(set) var messages: [Message] = []
    private(set) var lastError: String?
    /// Avancé toutes les 30 s pour qu'un message apparaisse ou disparaisse à l'heure.
    private var now: Date
    @ObservationIgnored private let backend: SupabaseBackend?
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private var ticker: Task<Void, Never>?

    init(backend: SupabaseBackend?, clock: any AppClock) {
        self.backend = backend
        self.clock = clock
        now = clock.now
        backend?.register(self)
    }

    var health: ServiceHealth { liveHealth(backend, lastError: lastError) }
    var visibleMessages: [Message] { Totem.visibleMessages(messages, at: now) }

    func start() async {
        guard ticker == nil else { return }
        let clock = clock
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await clock.sleep(for: .seconds(30))
                self?.now = clock.now
            }
        }
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        backend?.shutdown()
    }

    func refresh() async {
        now = clock.now
        await resync()
    }

    func resync() async {
        guard let client = try? signedInClient(backend) else { return }
        do {
            let data = try await client.from("messages").select().order("created_at", ascending: false).limit(100).execute().data
            messages = try SupabaseRowDecoding.decodeList(MessageRow.self, from: data, table: "messages").map(\.model)
            lastError = nil
        } catch {
            Log.supabase.error("Lecture des messages en échec : \(String(describing: error), privacy: .public)")
            lastError = SupabaseServiceError.describe(error)
        }
        now = clock.now
    }

    func apply(_ change: SupabaseTableChange) {
        switch change.kind {
        case .upsert(let data):
            guard let message = decode(MessageRow.self, data)?.model else { return }
            messages.removeAll { $0.id == message.id }
            messages.append(message)
        case .delete(let id):
            messages.removeAll { $0.id == id }
        }
        now = clock.now
    }

    func reset() {
        messages = []
        lastError = nil
    }
}

// MARK: Commandes

@MainActor
@Observable
final class LiveCommandsService: CommandsService, SupabaseSyncing {
    /// Filet de sécurité : un événement Realtime peut se perdre sans coupure visible.
    static let pendingPollInterval: Duration = .seconds(300)
    /// Les commandes en attente sont lues des plus récentes aux plus anciennes : des demandes à Claude
    /// restées longtemps `pending` ne peuvent pas masquer une commande qui vient d'arriver.
    static let pendingReadLimit = 50

    /// Lues des plus récentes, exécutées des plus anciennes.
    nonisolated static func deliveryOrder(_ commands: [RemoteCommand]) -> [RemoteCommand] {
        oldestFirst(commands, by: \.createdAt)
    }

    let mode = ServiceMode.live
    let tables = ["commands"]
    private(set) var recentCommands: [RemoteCommand] = []
    private(set) var lastError: String?
    @ObservationIgnored private var pending: [RemoteCommand.ID: RemoteCommand] = [:]
    @ObservationIgnored private let broadcast = Broadcast<RemoteCommand>()
    @ObservationIgnored private let backend: SupabaseBackend?
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private var poller: Task<Void, Never>?

    init(backend: SupabaseBackend?, clock: any AppClock) {
        self.backend = backend
        self.clock = clock
        backend?.register(self)
    }

    var health: ServiceHealth { liveHealth(backend, lastError: lastError) }

    func start() async {
        guard poller == nil, backend != nil else { return }
        let clock = clock
        poller = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await clock.sleep(for: Self.pendingPollInterval)
                } catch {
                    return
                }
                await self?.readPending()
            }
        }
    }

    func stop() {
        poller?.cancel()
        poller = nil
        broadcast.finish()
        backend?.shutdown()
    }

    /// Relecture légère des seules commandes en attente.
    func readPending() async {
        guard let client = try? signedInClient(backend) else { return }
        do {
            let data = try await client.from("commands").select().eq("status", value: "pending")
                .order("created_at", ascending: false).limit(Self.pendingReadLimit).execute().data
            for command in Self.deliveryOrder(try SupabaseRowDecoding.decodeList(CommandRow.self, from: data, table: "commands").map(\.model)) {
                receive(command)
            }
        } catch {
            Log.commands.error("Relecture des commandes en attente en échec : \(String(describing: error), privacy: .public)")
        }
    }

    /// Rejoue les commandes en attente déjà connues : l'abonné arrive souvent après la première lecture.
    func pendingCommands() -> AsyncStream<RemoteCommand> {
        let stream = broadcast.stream()
        for command in oldestFirst(Array(pending.values), by: \.createdAt) {
            broadcast.send(command)
        }
        return stream
    }

    func resync() async {
        guard let client = try? signedInClient(backend) else { return }
        do {
            let pendingData = try await client.from("commands").select().eq("status", value: "pending")
                .order("created_at", ascending: false).limit(Self.pendingReadLimit).execute().data
            let recentData = try await client.from("commands").select().order("created_at", ascending: false).limit(20).execute().data
            let pendingRows = try SupabaseRowDecoding.decodeList(CommandRow.self, from: pendingData, table: "commands").map(\.model)
            recentCommands = newestFirst(try SupabaseRowDecoding.decodeList(CommandRow.self, from: recentData, table: "commands").map(\.model),
                                         by: \.createdAt)
            lastError = nil
            for command in Self.deliveryOrder(pendingRows) { receive(command) }
        } catch {
            Log.commands.error("Lecture des commandes en échec : \(String(describing: error), privacy: .public)")
            lastError = SupabaseServiceError.describe(error)
        }
    }

    func apply(_ change: SupabaseTableChange) {
        guard case .upsert(let data) = change.kind, let command = decode(CommandRow.self, data)?.model else { return }
        receive(command)
    }

    func reset() {
        recentCommands = []
        pending = [:]
        lastError = nil
    }

    func complete(_ id: RemoteCommand.ID, status: CommandStatus, result: String?) async throws {
        let client = try signedInClient(backend)
        try await request {
            try await client.from("commands").update(CommandCompletion(status: status, result: result), returning: .minimal)
                .eq("id", value: id.uuidString).eq("status", value: CommandStatus.pending.rawValue).execute()
        }
        pending.removeValue(forKey: id)
        if let index = recentCommands.firstIndex(where: { $0.id == id }) {
            recentCommands[index].status = status
            recentCommands[index].result = result
        }
    }

    func requestFromClaude(action: String, params: [String: JSONValue]) async throws -> RemoteCommand.ID {
        let client = try signedInClient(backend)
        let payload = ClaudeRequestInsert(action: action, params: params)
        let data = try await request {
            try await client.from("commands").insert([payload], returning: .representation).execute().data
        }
        guard let command = try SupabaseRowDecoding.decodeList(CommandRow.self, from: data, table: "commands").first?.model else {
            throw SupabaseServiceError.failure("Demande à Claude non enregistrée.")
        }
        receive(command)
        return command.id
    }

    func fetchCommand(_ id: RemoteCommand.ID) async -> RemoteCommand? {
        guard let client = try? signedInClient(backend) else { return recentCommands.first { $0.id == id } }
        do {
            let data = try await client.from("commands").select().eq("id", value: id.uuidString).limit(1).execute().data
            guard let command = try SupabaseRowDecoding.decodeList(CommandRow.self, from: data, table: "commands").first?.model else {
                return nil
            }
            receive(command)
            return command
        } catch {
            Log.commands.error("Lecture d'une demande à Claude en échec : \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    private func receive(_ command: RemoteCommand) {
        recentCommands.removeAll { $0.id == command.id }
        recentCommands = Array(newestFirst(recentCommands + [command], by: \.createdAt).prefix(20))
        if command.status == .pending {
            pending[command.id] = command
            broadcast.send(command)
        } else {
            pending.removeValue(forKey: command.id)
        }
    }
}

// MARK: Présence

@MainActor
@Observable
final class LivePresenceService: PresenceService, SupabaseSyncing {
    let mode = ServiceMode.live
    let tables = ["presence_events"]
    private(set) var tracker = PresenceTracker()
    private(set) var recentEvents: [PresenceEvent] = []
    private(set) var lastError: String?
    @ObservationIgnored private var hasHistory = false
    @ObservationIgnored private let broadcast = Broadcast<PresenceTransition>()
    @ObservationIgnored private let backend: SupabaseBackend?

    init(backend: SupabaseBackend?) {
        self.backend = backend
        backend?.register(self)
    }

    var health: ServiceHealth { liveHealth(backend, lastError: lastError) }
    var state: PresenceState { tracker.state }
    var lastEvent: PresenceEvent? { tracker.lastEvent }

    func start() async {}

    func stop() {
        broadcast.finish()
        backend?.shutdown()
    }

    func transitions() -> AsyncStream<PresenceTransition> {
        broadcast.stream()
    }

    func resync() async {
        guard let client = try? signedInClient(backend) else { return }
        do {
            let data = try await client.from("presence_events").select().order("created_at", ascending: false).limit(20).execute().data
            let events = try SupabaseRowDecoding.decodeList(PresenceEventRow.self, from: data, table: "presence_events").map(\.model)
            lastError = nil
            if hasHistory {
                // Événements arrivés pendant une coupure : ce sont de vrais changements.
                for event in oldestFirst(events, by: \.createdAt) { receive(event) }
            } else {
                tracker = PresenceTracker(history: events)
                recentEvents = newestFirst(events, by: \.createdAt)
                hasHistory = true
                Log.presence.info("État de présence initial : \(self.tracker.state.rawValue, privacy: .public)")
            }
        } catch {
            Log.presence.error("Lecture de la présence en échec : \(String(describing: error), privacy: .public)")
            lastError = SupabaseServiceError.describe(error)
        }
    }

    func apply(_ change: SupabaseTableChange) {
        guard case .upsert(let data) = change.kind, let event = decode(PresenceEventRow.self, data)?.model else { return }
        receive(event)
    }

    func reset() {
        tracker = PresenceTracker()
        recentEvents = []
        hasHistory = false
        lastError = nil
    }

    private func receive(_ event: PresenceEvent) {
        if !recentEvents.contains(where: { $0.id == event.id }) {
            recentEvents = Array(newestFirst(recentEvents + [event], by: \.createdAt).prefix(20))
        }
        guard let transition = tracker.apply(event) else { return }
        Log.presence.info("Présence : \(transition.from.rawValue, privacy: .public) vers \(transition.to.rawValue, privacy: .public)")
        broadcast.send(transition)
    }
}

/// Ligne reçue en temps réel ; une ligne illisible est journalisée et ignorée.
private func decode<Row: Decodable>(_ type: Row.Type, _ data: Data) -> Row? {
    do {
        return try SupabaseRowDecoding.decode(Row.self, from: data)
    } catch {
        Log.supabase.error("Ligne temps réel ignorée (\(String(describing: Row.self), privacy: .public)) : \(String(describing: error), privacy: .public)")
        return nil
    }
}
