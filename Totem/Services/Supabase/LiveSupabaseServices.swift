import Foundation
import Supabase

/// Santé commune des services Live : configuration, session, dernière erreur.
@MainActor
private func liveHealth(_ backend: SupabaseBackend?, lastError: String?) -> ServiceHealth {
    guard let backend else { return .notConfigured("Renseigner l'URL et la clé publishable dans Réglages > Supabase.") }
    switch backend.authState {
    case .signedIn:
        if backend.isMissingMembership { return .degraded("Ce compte n'est pas dans la table members.") }
        if let lastError { return .degraded(lastError) }
        return .ok
    case .signingIn: return .loading
    case .failed(let message): return .unavailable(message)
    case .signedOut, .notConfigured: return .notConfigured("Se connecter dans Réglages > Supabase.")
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
    let tables = ["recipes", "shopping_items"]
    private(set) var recipes: [Recipe] = []
    private(set) var shoppingItems: [ShoppingItem] = []
    private(set) var lastError: String?
    @ObservationIgnored private let backend: SupabaseBackend?

    init(backend: SupabaseBackend?) {
        self.backend = backend
        backend?.register(self)
    }

    var health: ServiceHealth { liveHealth(backend, lastError: lastError) }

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
            recipes = newestFirst(try SupabaseRowDecoding.decodeList(RecipeRow.self, from: recipeData, table: "recipes").map(\.model),
                                  by: \.createdAt)
            shoppingItems = oldestFirst(try SupabaseRowDecoding.decodeList(ShoppingItemRow.self, from: itemData, table: "shopping_items")
                .map(\.model), by: \.createdAt)
            lastError = nil
        } catch {
            Log.supabase.error("Lecture des recettes en échec : \(String(describing: error), privacy: .public)")
            lastError = SupabaseServiceError.describe(error)
        }
    }

    func apply(_ change: SupabaseTableChange) {
        switch (change.table, change.kind) {
        case ("recipes", .upsert(let data)):
            guard let recipe = decode(RecipeRow.self, data)?.model else { return }
            recipes.removeAll { $0.id == recipe.id }
            recipes = newestFirst(recipes + [recipe], by: \.createdAt)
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
        lastError = nil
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
