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
    private let clock: any AppClock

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
                   createdAt: now.addingTimeInterval(-3600)),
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
                   createdAt: now.addingTimeInterval(-86_400)),
        ]
        shoppingItems = [
            ShoppingItem(id: UUID(), label: "Pain", quantity: nil, recipeId: nil, checked: false, createdAt: now.addingTimeInterval(-7200)),
            ShoppingItem(id: UUID(), label: "Lait", quantity: "1 L", recipeId: nil, checked: true, createdAt: now.addingTimeInterval(-7100)),
        ]
    }

    func start() async {}
    func stop() {}
    func refresh() async {}

    func generateShoppingList(from recipe: Recipe) async throws {
        for ingredient in recipe.ingredients {
            shoppingItems.append(ShoppingItem(id: UUID(), label: ingredient.name, quantity: ingredient.quantity,
                                              recipeId: recipe.id, checked: false, createdAt: clock.now))
        }
    }

    func addShoppingItem(label: String, quantity: String?) async throws {
        shoppingItems.append(ShoppingItem(id: UUID(), label: label, quantity: quantity, recipeId: nil, checked: false, createdAt: clock.now))
    }

    func setChecked(_ id: ShoppingItem.ID, _ checked: Bool) async throws {
        guard let index = shoppingItems.firstIndex(where: { $0.id == id }) else { return }
        shoppingItems[index].checked = checked
    }

    func deleteShoppingItem(_ id: ShoppingItem.ID) async throws {
        shoppingItems.removeAll { $0.id == id }
    }

    func clearCheckedItems() async throws {
        shoppingItems.removeAll { $0.checked }
    }
}

@MainActor
@Observable
final class DemoMessagesService: MessagesService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var visibleMessages: [Message]

    init(clock: any AppClock) {
        visibleMessages = [
            Message(id: UUID(), text: "Penser à rendre le livre à la médiathèque.", author: "Claude",
                    showFrom: nil, expiresAt: clock.now.addingTimeInterval(36_000), createdAt: clock.now.addingTimeInterval(-600)),
        ]
    }

    func start() async {}
    func stop() {}
    func refresh() async {}
}

@MainActor
@Observable
final class DemoCommandsService: CommandsService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var recentCommands: [RemoteCommand] = []
    private let broadcast = Broadcast<RemoteCommand>()

    func start() async {}
    func stop() {}

    func pendingCommands() -> AsyncStream<RemoteCommand> {
        broadcast.stream()
    }

    /// Injecte une commande comme si Claude l'avait écrite.
    func submit(_ command: RemoteCommand) {
        recentCommands.insert(command, at: 0)
        broadcast.send(command)
    }

    func complete(_ id: RemoteCommand.ID, status: CommandStatus, result: String?) async throws {
        guard let index = recentCommands.firstIndex(where: { $0.id == id }) else { return }
        recentCommands[index].status = status
        recentCommands[index].result = result
    }
}

@MainActor
@Observable
final class DemoPresenceService: PresenceService, PresenceSimulating {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var state = PresenceState.present
    private(set) var lastEvent: PresenceEvent?
    private let broadcast = Broadcast<PresenceTransition>()
    private let clock: any AppClock

    init(clock: any AppClock) {
        self.clock = clock
    }

    func start() async {}
    func stop() {}

    func transitions() -> AsyncStream<PresenceTransition> {
        broadcast.stream()
    }

    func simulate(_ kind: PresenceKind) async {
        let event = PresenceEvent(id: UUID(), kind: kind, source: .wifi, createdAt: clock.now)
        lastEvent = event
        let next: PresenceState = kind == .arrive ? .present : .absent
        guard next != state else { return }
        let transition = PresenceTransition(from: state, to: next, event: event)
        state = next
        broadcast.send(transition)
    }
}
