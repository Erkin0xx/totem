import Foundation

@MainActor
@Observable
final class DemoSupabaseAuthService: SupabaseAuthService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var state = AuthState.signedIn(email: "demo@totem.local")

    func start() async {}
    func signIn(email: String, password: String) async { state = .signedIn(email: email) }
    func signOut() async { state = .signedOut }
}

@MainActor
@Observable
final class DemoRecipesService: RecipesService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var recipes: [Recipe]
    private(set) var shoppingItems: [ShoppingItem] = []
    private(set) var allMealIdeas: [MealIdea] = []
    private(set) var foodPreferences: [FoodPreference] = []
    private let clock: any AppClock

    var mealIdeas: [MealIdea] { MealIdeaRules.ordered(allMealIdeas) }

    init(clock: any AppClock) {
        self.clock = clock
        let now = clock.now
        recipes = [
            Recipe(id: UUID(uuidString: "6F1C2A10-0000-4000-8000-000000000001")!, title: "Gratin dauphinois", servings: 4,
                   ingredients: [
                       Ingredient(name: "Pommes de terre", quantity: "1 kg"),
                       Ingredient(name: "Crème entière", quantity: "40 cl"),
                       Ingredient(name: "Lait", quantity: "20 cl"),
                       Ingredient(name: "Ail", quantity: "1 gousse"),
                       Ingredient(name: "Muscade", quantity: nil),
                   ],
                   steps: [
                       RecipeStep(text: "Préchauffer le four à 180 degrés.", durationSec: nil),
                       RecipeStep(text: "Éplucher les pommes de terre et les couper en fines rondelles.", durationSec: nil),
                       RecipeStep(text: "Frotter le plat avec l'ail, y ranger les rondelles en couches.", durationSec: nil),
                       RecipeStep(text: "Verser la crème et le lait, saler, poivrer, râper un peu de muscade.", durationSec: nil),
                       RecipeStep(text: "Cuire au four.", durationSec: 3600),
                   ],
                   createdAt: now.addingTimeInterval(-3600),
                   kcalPerServing: 410, isFavorite: true),
            Recipe(id: UUID(uuidString: "6F1C2A10-0000-4000-8000-000000000002")!, title: "Riz sauté aux légumes", servings: 2,
                   ingredients: [
                       Ingredient(name: "Riz", quantity: "200 g"),
                       Ingredient(name: "Poivron", quantity: "1"),
                       Ingredient(name: "Œufs", quantity: "2"),
                       Ingredient(name: "Sauce soja", quantity: "3 c. à soupe"),
                   ],
                   steps: [
                       RecipeStep(text: "Cuire le riz.", durationSec: 660),
                       RecipeStep(text: "Faire revenir le poivron en lanières.", durationSec: 300),
                       RecipeStep(text: "Ajouter le riz, les œufs battus et la sauce soja, mélanger à feu vif.", durationSec: 180),
                   ],
                   createdAt: now.addingTimeInterval(-86_400),
                   kcalTotal: 1040),
        ]
        allMealIdeas = DemoMealIdeas.ideas(now: now)
        foodPreferences = DemoMealIdeas.preferences(now: now)
        shoppingItems = [
            ShoppingItem(id: UUID(), label: "Pain", quantity: nil, recipeId: nil, checked: false, createdAt: now.addingTimeInterval(-7200)),
            ShoppingItem(id: UUID(), label: "Lait", quantity: "1 L", recipeId: nil, checked: true, createdAt: now.addingTimeInterval(-7100)),
            ShoppingItem(id: UUID(), label: "Tomates cerises", quantity: "1 barquette", recipeId: nil, checked: false,
                         createdAt: now.addingTimeInterval(-1800), author: "Léa"),
        ]
    }

    func start() async {}
    func stop() {}
    func refresh() async {}

    func generateShoppingList(from recipe: Recipe) async throws {
        let plan = ShoppingListBuilder.plan(for: recipe, existing: shoppingItems)
        for draft in plan.additions {
            shoppingItems.append(ShoppingItem(id: UUID(), label: draft.label, quantity: draft.quantity,
                                              recipeId: draft.recipeId, checked: false, createdAt: clock.now))
        }
    }

    func addShoppingItem(label: String, quantity: String?) async throws {
        let input = try Contract.shoppingInput(label: label, quantity: quantity)
        shoppingItems.append(ShoppingItem(id: UUID(), label: input.label, quantity: input.quantity, recipeId: nil,
                                          checked: false, createdAt: clock.now))
    }

    func setChecked(_ id: ShoppingItem.ID, _ checked: Bool) async throws {
        guard let index = shoppingItems.firstIndex(where: { $0.id == id }) else { throw ContractError.itemNotFound }
        shoppingItems[index] = ShoppingItemPatch(checked: checked).applied(to: shoppingItems[index])
    }

    func deleteShoppingItem(_ id: ShoppingItem.ID) async throws {
        guard shoppingItems.contains(where: { $0.id == id }) else { throw ContractError.itemNotFound }
        shoppingItems.removeAll { $0.id == id }
    }

    func clearCheckedItems() async throws {
        shoppingItems.removeAll { $0.checked }
    }

    func setFavorite(_ id: Recipe.ID, _ isFavorite: Bool) async throws {
        guard let index = recipes.firstIndex(where: { $0.id == id }) else { throw ContractError.recipeNotFound }
        recipes[index].isFavorite = isFavorite
    }

    func acceptMealIdea(_ id: MealIdea.ID, createRecipe: Bool) async throws -> String {
        guard let index = allMealIdeas.firstIndex(where: { $0.id == id }) else { throw MealIdeaError.notFound }
        let plan = try MealIdeaRules.acceptance(of: allMealIdeas[index], createRecipe: createRecipe, existing: shoppingItems,
                                                existingRecipeIds: Set(recipes.map(\.id)), now: clock.now)
        if let recipe = plan.recipe {
            recipes = newestFirst(recipes + [recipe], by: \.createdAt)
        }
        for draft in plan.shopping.additions {
            shoppingItems.append(ShoppingItem(id: UUID(), label: draft.label, quantity: draft.quantity,
                                              recipeId: draft.recipeId, checked: false, createdAt: clock.now))
        }
        allMealIdeas[index].status = .accepted
        allMealIdeas[index].recipeId = plan.recipeId
        allMealIdeas[index].respondedAt = clock.now
        return plan.summary
    }

    func rejectMealIdea(_ id: MealIdea.ID, choice: MealRejectionChoice?, ingredient: String?) async throws {
        guard let index = allMealIdeas.firstIndex(where: { $0.id == id }) else { throw MealIdeaError.notFound }
        let plan = try MealIdeaRules.rejection(of: allMealIdeas[index], choice: choice, ingredient: ingredient, existing: foodPreferences)
        if let draft = plan.preference {
            foodPreferences.append(FoodPreference(id: UUID(), kind: draft.kind, value: draft.value, source: "totem",
                                                  mealIdeaId: draft.mealIdeaId, createdAt: clock.now))
        }
        allMealIdeas[index].status = .rejected
        allMealIdeas[index].rejectionReason = plan.reason
        allMealIdeas[index].respondedAt = clock.now
    }
}

/// Idées repas et préférences de démonstration, réalistes pour un dîner en semaine.
enum DemoMealIdeas {
    static func ideas(now: Date) -> [MealIdea] {
        [
            MealIdea(id: UUID(uuidString: "7A2D3B20-0000-4000-8000-000000000001")!,
                     title: "Curry de pois chiches aux épinards",
                     description: "Végétarien, prêt en 30 minutes, se garde bien pour le lendemain midi.",
                     servings: 4,
                     ingredients: [
                         Ingredient(name: "Pois chiches", quantity: "2 boîtes"),
                         Ingredient(name: "Épinards frais", quantity: "200 g"),
                         Ingredient(name: "Lait de coco", quantity: "40 cl"),
                         Ingredient(name: "Oignon", quantity: "1"),
                         Ingredient(name: "Pâte de curry", quantity: "2 c. à soupe"),
                         Ingredient(name: "Riz basmati", quantity: "300 g"),
                     ],
                     steps: [
                         RecipeStep(text: "Émincer l'oignon et le faire revenir avec la pâte de curry.", durationSec: 300),
                         RecipeStep(text: "Ajouter les pois chiches égouttés et le lait de coco, laisser mijoter.", durationSec: 900),
                         RecipeStep(text: "Cuire le riz.", durationSec: 660),
                         RecipeStep(text: "Incorporer les épinards hors du feu et servir avec le riz.", durationSec: nil),
                     ],
                     kcalPerServing: 540, status: .proposed, rejectionReason: nil, recipeId: nil, respondedAt: nil,
                     createdAt: now.addingTimeInterval(-1800)),
            MealIdea(id: UUID(uuidString: "7A2D3B20-0000-4000-8000-000000000002")!,
                     title: "Saumon au four, quinoa et brocolis",
                     description: "Léger et riche en protéines.",
                     servings: 2,
                     ingredients: [
                         Ingredient(name: "Pavés de saumon", quantity: "2"),
                         Ingredient(name: "Quinoa", quantity: "150 g"),
                         Ingredient(name: "Brocoli", quantity: "1"),
                         Ingredient(name: "Citron", quantity: "1"),
                         Ingredient(name: "Pain", quantity: nil),
                     ],
                     steps: [],
                     kcalPerServing: 480, status: .proposed, rejectionReason: nil, recipeId: nil, respondedAt: nil,
                     createdAt: now.addingTimeInterval(-1700)),
            MealIdea(id: UUID(uuidString: "7A2D3B20-0000-4000-8000-000000000003")!,
                     title: "Tartiflette",
                     description: nil,
                     servings: 4,
                     ingredients: [Ingredient(name: "Reblochon", quantity: "1"), Ingredient(name: "Pommes de terre", quantity: "1 kg")],
                     steps: [],
                     kcalPerServing: 890, status: .rejected, rejectionReason: "Trop calorique", recipeId: nil,
                     respondedAt: now.addingTimeInterval(-86_000), createdAt: now.addingTimeInterval(-90_000)),
        ]
    }

    static func preferences(now: Date) -> [FoodPreference] {
        [
            FoodPreference(id: UUID(), kind: .like, value: "Cuisine indienne", source: "claude", mealIdeaId: nil,
                           createdAt: now.addingTimeInterval(-600_000)),
            FoodPreference(id: UUID(), kind: .dislike, value: "Coriandre", source: "claude", mealIdeaId: nil,
                           createdAt: now.addingTimeInterval(-500_000)),
            FoodPreference(id: UUID(), kind: .diet, value: "Moins de viande rouge en semaine", source: "claude", mealIdeaId: nil,
                           createdAt: now.addingTimeInterval(-400_000)),
            FoodPreference(id: UUID(), kind: .note, value: "Plats plus légers de préférence", source: "totem",
                           mealIdeaId: UUID(uuidString: "7A2D3B20-0000-4000-8000-000000000003"),
                           createdAt: now.addingTimeInterval(-86_000)),
        ]
    }
}

@MainActor
@Observable
final class DemoMessagesService: MessagesService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var messages: [Message]
    private var now: Date
    @ObservationIgnored private let clock: any AppClock

    init(clock: any AppClock) {
        self.clock = clock
        now = clock.now
        messages = [
            Message(id: UUID(), text: "Je rentre vers 19 h, je m'occupe du pain. Bisous !", author: "Léa",
                    showFrom: nil, expiresAt: clock.now.addingTimeInterval(86_100), createdAt: clock.now.addingTimeInterval(-300)),
            Message(id: UUID(), text: "Penser à rendre le livre à la médiathèque.", author: "Claude",
                    showFrom: nil, expiresAt: clock.now.addingTimeInterval(36_000), createdAt: clock.now.addingTimeInterval(-600)),
            Message(id: UUID(), text: "Le plombier passe demain matin.", author: "Claude",
                    showFrom: clock.now.addingTimeInterval(-3600), expiresAt: nil, createdAt: clock.now.addingTimeInterval(-7200)),
            Message(id: UUID(), text: "Message programmé pour plus tard, encore caché.", author: "Claude",
                    showFrom: clock.now.addingTimeInterval(86_400), expiresAt: nil, createdAt: clock.now.addingTimeInterval(-60)),
        ]
    }

    var visibleMessages: [Message] { Totem.visibleMessages(messages, at: now) }

    func start() async {}
    func stop() {}

    func refresh() async {
        now = clock.now
    }
}

@MainActor
@Observable
final class DemoCommandsService: CommandsService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var recentCommands: [RemoteCommand] = []
    private let broadcast = Broadcast<RemoteCommand>()
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private let answerDelay: Duration

    /// `answerDelay` : temps que met le faux Claude à répondre à une demande ; zéro, tout de suite.
    init(clock: any AppClock = SystemClock(), answerDelay: Duration = .seconds(20)) {
        self.clock = clock
        self.answerDelay = answerDelay
    }

    func start() async {}
    func stop() {}

    func pendingCommands() -> AsyncStream<RemoteCommand> {
        broadcast.stream()
    }

    /// Injecte une commande comme si Claude l'avait écrite.
    func submit(_ command: RemoteCommand) {
        recentCommands.insert(command, at: 0)
        if recentCommands.count > 20 { recentCommands.removeLast() }
        broadcast.send(command)
    }

    func complete(_ id: RemoteCommand.ID, status: CommandStatus, result: String?) async throws {
        guard let index = recentCommands.firstIndex(where: { $0.id == id }) else { return }
        recentCommands[index].status = status
        recentCommands[index].result = result
    }

    /// La demande passe par le même flux que les commandes (le runner doit l'ignorer), puis un faux
    /// Claude y répond après `answerDelay`.
    func requestFromClaude(action: String, params: [String: JSONValue]) async throws -> RemoteCommand.ID {
        let command = RemoteCommand(id: UUID(), action: action, params: params, status: .pending, result: nil,
                                    source: ClaudeRequest.source, createdAt: clock.now)
        submit(command)
        let answer = Self.demoIdea(for: params["label"]?.stringValue ?? "")
        if answerDelay == .zero {
            try? await complete(command.id, status: .done, result: answer)
        } else {
            let clock = clock, delay = answerDelay
            Task { [weak self] in
                try? await clock.sleep(for: delay)
                try? await self?.complete(command.id, status: .done, result: answer)
            }
        }
        return command.id
    }

    private static func demoIdea(for label: String) -> String {
        if label.matchKey.contains("rencontre") {
            return "Refaire votre premier rendez-vous : même quartier, même table si possible, et une photo de ce jour-là glissée dans une carte."
        }
        return "Un dîner surprise au restaurant du marché Victor Hugo, réservé pour deux, avec un petit mot écrit à la main."
    }
}

@MainActor
@Observable
final class DemoPresenceService: PresenceService, PresenceSimulating {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var state = PresenceState.present
    private(set) var lastEvent: PresenceEvent?
    private(set) var recentEvents: [PresenceEvent] = []
    private let broadcast = Broadcast<PresenceTransition>()
    private let clock: any AppClock

    init(clock: any AppClock) {
        self.clock = clock
        let arrival = PresenceEvent(id: UUID(), kind: .arrive, source: .wifi, createdAt: clock.now.addingTimeInterval(-5400))
        lastEvent = arrival
        recentEvents = [arrival, PresenceEvent(id: UUID(), kind: .leave, source: .location, createdAt: clock.now.addingTimeInterval(-30_000))]
    }

    func start() async {}
    func stop() {}

    func transitions() -> AsyncStream<PresenceTransition> {
        broadcast.stream()
    }

    func simulate(_ kind: PresenceKind) async {
        let event = PresenceEvent(id: UUID(), kind: kind, source: .wifi, createdAt: clock.now)
        lastEvent = event
        recentEvents = Array(([event] + recentEvents).prefix(20))
        let next: PresenceState = kind == .arrive ? .present : .absent
        guard next != state else { return }
        let transition = PresenceTransition(from: state, to: next, event: event)
        state = next
        broadcast.send(transition)
    }
}
