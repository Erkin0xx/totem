import Foundation
import Testing
@testable import Totem

/// Les services Live traités sans réseau : ce que le temps réel leur apporte, et l'état sans projet.
@MainActor
struct LiveServicesTests {
    func row(_ json: String) -> SupabaseTableChange.Kind {
        .upsert(Data(json.utf8))
    }

    func presence(_ id: String, _ kind: String, _ time: String) -> SupabaseTableChange {
        SupabaseTableChange(table: "presence_events",
                            kind: row(#"{"id": "\#(id)", "kind": "\#(kind)", "source": "wifi", "created_at": "\#(time)"}"#))
    }

    @Test func notConfiguredServicesStayUsable() async {
        let settings = SettingsStore(store: InMemoryLocalStore())
        let services = SupabaseServicesFactory.make(mode: .live, environment: .preview(), settings: settings)
        #expect(services.auth.state == .notConfigured)
        #expect(services.recipes.health == .notConfigured("Renseigner l'URL et la clé publishable dans Réglages, Avancé, Supabase."))
        #expect(services.recipes.recipes.isEmpty)
        await #expect(throws: SupabaseServiceError.notConfigured) {
            try await services.recipes.addShoppingItem(label: "Pain", quantity: nil)
        }
        await services.recipes.refresh()
        #expect(services.presence.state == .unknown)
    }

    @Test func configuredButSignedOut() {
        let settings = SettingsStore(store: InMemoryLocalStore())
        settings.value.supabase.projectURL = "https://exemple.supabase.co"
        settings.value.supabase.publishableKey = "sb_publishable_test"
        let services = SupabaseServicesFactory.make(mode: .live, environment: .preview(), settings: settings)
        #expect(services.auth.mode == .live)
        #expect(services.auth.state == .signedOut)
        #expect(services.recipes.health == .notConfigured("Se connecter dans Réglages, Avancé, Supabase."))
    }

    @Test func presenceEmitsOnlyRealChanges() async {
        let service = LivePresenceService(backend: nil)
        let stream = service.transitions()
        service.apply(presence("44444444-4444-4444-8444-444444444441", "arrive", "2026-12-06T18:00:00Z"))
        service.apply(presence("44444444-4444-4444-8444-444444444442", "arrive", "2026-12-06T18:01:00Z"))
        service.apply(presence("44444444-4444-4444-8444-444444444443", "leave", "2026-12-06T19:00:00+00:00"))
        service.stop()
        var received: [PresenceState] = []
        for await transition in stream { received.append(transition.to) }
        #expect(received == [.present, .absent])
        #expect(service.state == .absent)
        #expect(service.recentEvents.count == 3)
    }

    @Test func commandsArePublishedAndReplayedToLateSubscribers() async {
        let service = LiveCommandsService(backend: nil, clock: TestClock(iso("2026-12-06T21:00:00Z")))
        let id = "33333333-3333-4333-8333-333333333333"
        service.apply(SupabaseTableChange(table: "commands", kind: row(
            #"{"id": "\#(id)", "action": "all.off", "params": {}, "status": "pending", "result": null, "source": "claude", "created_at": "2026-12-06T21:00:00Z"}"#)))
        let late = service.pendingCommands()
        service.stop()
        var received: [String] = []
        for await command in late { received.append(command.id.uuidString.lowercased()) }
        #expect(received == [id])
        #expect(service.recentCommands.first?.status == .pending)
    }

    @Test func recipesFollowRealtimeChanges() {
        let service = LiveRecipesService(backend: nil)
        let recipeId = "6f1c2a10-0000-4000-8000-000000000001"
        service.apply(SupabaseTableChange(table: "recipes", kind: row(SupabaseRowsTests.gratinJSON)))
        service.apply(SupabaseTableChange(table: "recipes", kind: row(#"{"id": "bad"}"#)))
        service.apply(SupabaseTableChange(table: "shopping_items", kind: row(
            #"{"id": "11111111-1111-4111-8111-111111111111", "label": "Lait", "quantity": null, "recipe_id": "\#(recipeId)", "checked": false, "created_at": "2026-12-06T22:00:00Z"}"#)))
        #expect(service.recipes.map(\.title) == ["Gratin"])
        #expect(service.shoppingItems.first?.recipeId == UUID(uuidString: recipeId))

        service.apply(SupabaseTableChange(table: "recipes", kind: .delete(UUID(uuidString: recipeId)!)))
        #expect(service.recipes.isEmpty)
        #expect(service.shoppingItems.first?.recipeId == nil)

        service.apply(SupabaseTableChange(table: "shopping_items", kind: .delete(UUID(uuidString: "11111111-1111-4111-8111-111111111111")!)))
        #expect(service.shoppingItems.isEmpty)
    }

    @Test func messagesAreFilteredByVisibility() {
        let service = LiveMessagesService(backend: nil, clock: TestClock(iso("2026-12-06T12:00:00Z")))
        service.apply(SupabaseTableChange(table: "messages", kind: row(
            #"{"id": "22222222-2222-4222-8222-222222222221", "text": "Visible", "show_from": null, "expires_at": null, "created_at": "2026-12-06T10:00:00Z"}"#)))
        service.apply(SupabaseTableChange(table: "messages", kind: row(
            #"{"id": "22222222-2222-4222-8222-222222222222", "text": "Plus tard", "show_from": "2026-12-07T08:00:00+01:00", "expires_at": null, "created_at": "2026-12-06T11:00:00Z"}"#)))
        #expect(service.visibleMessages.map(\.text) == ["Visible"])
    }
}

@MainActor
struct DemoKitchenServicesTests {
    @Test func demoShoppingListUsesTheBuilderAndContracts() async throws {
        let service = DemoRecipesService(clock: TestClock(iso("2026-12-06T12:00:00Z")))
        let gratin = try #require(service.recipes.first)
        try await service.generateShoppingList(from: gratin)
        let count = service.shoppingItems.count
        try await service.generateShoppingList(from: gratin)
        #expect(service.shoppingItems.count == count)
        await #expect(throws: ContractError.invalid("libellé")) { try await service.addShoppingItem(label: "  ", quantity: nil) }
        try await service.addShoppingItem(label: " Beurre ", quantity: " ")
        #expect(service.shoppingItems.last?.label == "Beurre")
        #expect(service.shoppingItems.last?.quantity == nil)
        try await service.clearCheckedItems()
        #expect(service.shoppingItems.allSatisfy { !$0.checked })
    }

    @Test func demoMessagesHideFutureOnes() {
        let service = DemoMessagesService(clock: TestClock(iso("2026-12-06T12:00:00Z")))
        #expect(service.visibleMessages.count == 3)
        #expect(!service.visibleMessages.contains { $0.text.contains("encore caché") })
        #expect(service.visibleMessages.first?.author == "Léa")
    }
}
