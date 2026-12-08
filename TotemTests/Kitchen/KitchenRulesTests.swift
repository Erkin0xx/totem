import Foundation
import Testing
@testable import Totem

struct MessageRulesTests {
    let now = iso("2026-12-06T12:00:00.000Z")

    func message(showFrom: String? = nil, expiresAt: String? = nil) -> Message {
        Message(id: UUID(), text: "Mot", author: nil, showFrom: showFrom.map(iso), expiresAt: expiresAt.map(iso), createdAt: now)
    }

    @Test func withoutDatesIsVisible() {
        #expect(isMessageVisible(message(), at: now))
    }

    @Test func showFromIsInclusive() {
        #expect(!isMessageVisible(message(showFrom: "2026-12-06T12:00:00.001Z"), at: now))
        #expect(isMessageVisible(message(showFrom: "2026-12-06T12:00:00.000Z"), at: now))
        #expect(isMessageVisible(message(showFrom: "2026-12-05T12:00:00Z"), at: now))
    }

    @Test func expiresAtIsExclusive() {
        #expect(isMessageVisible(message(expiresAt: "2026-12-06T12:00:00.001Z"), at: now))
        #expect(!isMessageVisible(message(expiresAt: "2026-12-06T12:00:00.000Z"), at: now))
        #expect(!isMessageVisible(message(expiresAt: "2026-12-01T12:00:00Z"), at: now))
    }

    @Test func instantsAreComparedAcrossTimeZones() {
        #expect(isMessageVisible(message(showFrom: "2026-12-06T13:30:00+02:00", expiresAt: "2026-12-06T13:00:00+00:30"), at: now))
        #expect(!isMessageVisible(message(showFrom: "2026-12-06T08:00:00Z", expiresAt: "2026-12-06T09:00:00Z"), at: now))
    }

    @Test func messageDateNormalization() throws {
        #expect(try Contract.messageDate(nil) == nil)
        #expect(try Contract.messageDate("2026-12-07T08:00:00+01:00") == iso("2026-12-07T07:00:00Z"))
        for refused in ["demain", "2026-12-07T08:00:00", "2026-12-07"] {
            #expect(throws: ContractError.invalid("date")) { try Contract.messageDate(refused) }
        }
    }

    @Test func visibleMessagesAreNewestFirst() {
        var old = message()
        old.createdAt = iso("2026-12-01T00:00:00Z")
        let hidden = message(expiresAt: "2026-12-01T00:00:00Z")
        let recent = message()
        #expect(visibleMessages([old, hidden, recent], at: now).map(\.id) == [recent.id, old.id])
    }
}

struct SortingTests {
    struct Item: Equatable {
        var name: String
        var createdAt: Date
    }

    let a = Item(name: "a", createdAt: iso("2026-12-01T00:00:00Z"))
    let b = Item(name: "b", createdAt: iso("2026-12-02T00:00:00Z"))
    let c = Item(name: "c", createdAt: iso("2026-12-02T00:00:00Z"))
    let d = Item(name: "d", createdAt: iso("2026-12-03T00:00:00Z"))

    @Test func newestFirstBreaksTiesWithTheLastAdded() {
        #expect(newestFirst([a, b, c, d], by: \.createdAt).map(\.name) == ["d", "c", "b", "a"])
        #expect(newestFirst([d, b, a, c], by: \.createdAt).map(\.name) == ["d", "c", "b", "a"])
    }

    @Test func oldestFirstKeepsInsertionOrderOnTies() {
        #expect(oldestFirst([d, b, c, a], by: \.createdAt).map(\.name) == ["a", "b", "c", "d"])
        #expect(oldestFirst([c, b], by: \.createdAt).map(\.name) == ["c", "b"])
    }

    @Test func inputIsNotModified() {
        let input = [d, b, c, a]
        _ = newestFirst(input, by: \.createdAt)
        _ = oldestFirst(input, by: \.createdAt)
        #expect(input.map(\.name) == ["d", "b", "c", "a"])
    }
}

struct ContractTests {
    func recipe(title: String = "Gratin", steps: [RecipeStep] = [RecipeStep(text: "Cuire", durationSec: 60)]) -> Recipe {
        Recipe(id: UUID(), title: title, servings: 4, ingredients: [Ingredient(name: " Lait ", quantity: "")], steps: steps, createdAt: .now)
    }

    @Test func titleIsTrimmed() throws {
        let clean = try Contract.recipe(recipe(title: "  Gratin dauphinois  "))
        #expect(clean.title == "Gratin dauphinois")
        #expect(clean.ingredients == [Ingredient(name: "Lait", quantity: "")])
    }

    @Test func refusals() {
        #expect(throws: ContractError.invalid("étapes")) { try Contract.recipe(recipe(steps: [])) }
        #expect(throws: ContractError.invalid("titre")) { try Contract.recipe(recipe(title: String(repeating: "a", count: 161))) }
        #expect(throws: ContractError.invalid("durée d'étape")) {
            try Contract.recipe(recipe(steps: [RecipeStep(text: "Cuire", durationSec: 0)]))
        }
        #expect(throws: ContractError.invalid("libellé")) { try Contract.shoppingInput(label: "   ", quantity: nil) }
        #expect(throws: ContractError.invalid("message")) { try Contract.message(text: " ", author: nil) }
        #expect(throws: ContractError.invalid("quantité")) {
            try Contract.shoppingInput(label: "Lait", quantity: String(repeating: "1", count: 61))
        }
    }

    @Test func emptyShoppingQuantityBecomesNil() throws {
        let input = try Contract.shoppingInput(label: " Pain ", quantity: "  ")
        #expect(input.label == "Pain")
        #expect(input.quantity == nil)
    }
}

struct ShoppingListBuilderTests {
    let recipeId = UUID()

    func recipe(_ ingredients: [Ingredient]) -> Recipe {
        Recipe(id: recipeId, title: "Recette", servings: 2, ingredients: ingredients, steps: [RecipeStep(text: "Cuire", durationSec: nil)],
               createdAt: .now)
    }

    func item(_ label: String, checked: Bool = false) -> ShoppingItem {
        ShoppingItem(id: UUID(), label: label, quantity: nil, recipeId: nil, checked: checked, createdAt: .now)
    }

    @Test func addsEveryIngredientWithItsQuantityAsText() {
        let plan = ShoppingListBuilder.plan(for: recipe([Ingredient(name: "Riz", quantity: "200 g"), Ingredient(name: "Œufs", quantity: nil)]),
                                            existing: [])
        #expect(plan.additions == [ShoppingDraft(label: "Riz", quantity: "200 g", recipeId: recipeId),
                                   ShoppingDraft(label: "Œufs", quantity: nil, recipeId: recipeId)])
        #expect(plan.alreadyListed.isEmpty)
        #expect(plan.summary == "2 articles ajoutés.")
    }

    @Test func skipsWhatIsAlreadyListedUnchecked() {
        let plan = ShoppingListBuilder.plan(
            for: recipe([Ingredient(name: "Creme entiere", quantity: "40 cl"), Ingredient(name: "Lait", quantity: "20 cl"),
                         Ingredient(name: "Pain", quantity: nil)]),
            existing: [item(" Crème Entière "), item("Lait", checked: true)]
        )
        #expect(plan.additions.map(\.label) == ["Lait", "Pain"])
        #expect(plan.alreadyListed == ["Creme entiere"])
        #expect(plan.summary == "2 articles ajoutés, 1 déjà dans la liste.")
    }

    @Test func repeatedIngredientIsMergedWithoutArithmetic() {
        let plan = ShoppingListBuilder.plan(
            for: recipe([Ingredient(name: "Beurre", quantity: "30 g"), Ingredient(name: "beurre", quantity: "20 g"),
                         Ingredient(name: "Sel", quantity: nil), Ingredient(name: "Sel", quantity: "1 pincée")]),
            existing: []
        )
        #expect(plan.additions.map(\.label) == ["Beurre", "Sel"])
        #expect(plan.additions.map(\.quantity) == ["30 g + 20 g", "1 pincée"])
    }

    @Test func cleansNamesAndQuantities() {
        let plan = ShoppingListBuilder.plan(
            for: recipe([Ingredient(name: "   ", quantity: "1"), Ingredient(name: " Ail ", quantity: "  "),
                         Ingredient(name: "Farine", quantity: String(repeating: "x", count: 80))]),
            existing: []
        )
        #expect(plan.additions.map(\.label) == ["Ail", "Farine"])
        #expect(plan.additions[0].quantity == nil)
        #expect(plan.additions[1].quantity?.count == 60)
    }

    @Test func everythingListedSummary() {
        let plan = ShoppingListBuilder.plan(for: recipe([Ingredient(name: "Pain", quantity: nil)]), existing: [item("pain")])
        #expect(plan.additions.isEmpty)
        #expect(plan.summary == "Tout est déjà dans la liste.")
    }

    @Test func notificationBodyListsUncheckedItemsInOrder() {
        var lait = item("Lait")
        lait.quantity = "1 L"
        #expect(ShoppingListBuilder.notificationBody([item("Pain"), item("Beurre", checked: true), lait]) == "- Pain\n- Lait (1 L)")
        #expect(ShoppingListBuilder.notificationBody([item("Beurre", checked: true)]) == nil)
    }
}

struct KitchenTimerRulesTests {
    let start = iso("2026-12-06T19:00:00Z")

    @Test func countdownPauseAndResume() {
        var timer = KitchenTimer.started(name: "Riz", duration: 660, at: start)
        #expect(timer.remaining(at: start.addingTimeInterval(60)) == 600)
        timer = timer.paused(at: start.addingTimeInterval(60))
        #expect(timer.isPaused)
        #expect(timer.remaining(at: start.addingTimeInterval(3600)) == 600)
        #expect(!timer.isFinished(at: start.addingTimeInterval(3600)))
        timer = timer.resumed(at: start.addingTimeInterval(120))
        #expect(timer.endsAt == start.addingTimeInterval(720))
        #expect(!timer.isFinished(at: start.addingTimeInterval(719)))
        #expect(timer.isFinished(at: start.addingTimeInterval(720)))
        #expect(timer.progress(at: start.addingTimeInterval(720)) == 1)
    }

    @Test func pauseAndResumeAreIdempotent() {
        let timer = KitchenTimer.started(name: "Pâtes", duration: 540, at: start)
        #expect(timer.resumed(at: start.addingTimeInterval(10)) == timer)
        let paused = timer.paused(at: start.addingTimeInterval(10))
        #expect(paused.paused(at: start.addingTimeInterval(50)) == paused)
    }

    @Test func formats() {
        #expect(KitchenFormat.countdown(659.2) == "11:00")
        #expect(KitchenFormat.countdown(3600) == "1:00:00")
        #expect(KitchenFormat.countdown(0) == "0:00")
        // Espaces insécables : « 1 h » ne se coupe jamais entre le chiffre et l'unité.
        #expect(KitchenFormat.duration(45) == "45\u{00A0}s")
        #expect(KitchenFormat.duration(660) == "11\u{00A0}min")
        #expect(KitchenFormat.duration(3600) == "1\u{00A0}h")
        #expect(KitchenFormat.duration(5400) == "1\u{00A0}h\u{00A0}30")
        #expect(KitchenFormat.duration(1e20) == "0\u{00A0}s")
        #expect(!KitchenFormat.duration(5400).contains(" "))
        #expect(KitchenFormat.count(1, "personne") == "1\u{00A0}personne")
        #expect(KitchenFormat.count(4, "personne") == "4\u{00A0}personnes")
        #expect(KitchenFormat.count(0, "étape") == "0\u{00A0}étape")
    }
}
