import Foundation
import Testing
@testable import Totem

struct ShortcutLinkRulesTests {
    let id = "1a2b3c4d5e6f708192a3b4c5d6e7f809"
    var canonical: URL { URL(string: "https://www.icloud.com/shortcuts/\(id)")! }

    @Test func acceptsTheLinkCopiedFromShortcuts() {
        #expect(ShortcutLinkRules.parse("https://www.icloud.com/shortcuts/\(id)") == .valid(canonical))
    }

    @Test func normalizesTheUsualVariants() {
        for text in [
            "  https://www.icloud.com/shortcuts/\(id)\n",
            "https://icloud.com/shortcuts/\(id)",
            "http://www.icloud.com/shortcuts/\(id)",
            "www.icloud.com/shortcuts/\(id)",
            "icloud.com/shortcuts/\(id)",
            "https://www.icloud.com/shortcuts/\(id)/",
            "https://WWW.iCloud.com/Shortcuts/\(id)",
            "https://www.icloud.com/shortcuts/\(id)?pk=1#haut",
        ] {
            #expect(ShortcutLinkRules.parse(text) == .valid(canonical), "\(text)")
        }
    }

    @Test func emptyFieldMeansNoLink() {
        #expect(ShortcutLinkRules.parse("") == .empty)
        #expect(ShortcutLinkRules.parse("  \n ") == .empty)
    }

    @Test func refusesEverythingElse() {
        for text in [
            "https://www.icloud.com/shortcuts/",
            "https://www.icloud.com/shortcuts/abc",
            "https://www.icloud.com/shortcuts/\(id)/extra",
            "https://www.icloud.com/shortcuts//\(id)",
            "https://www.icloud.com/photos/\(id)",
            "https://www.icloud.com.evil.example/shortcuts/\(id)",
            "https://evil.example/shortcuts/\(id)",
            "https://user@www.icloud.com/shortcuts/\(id)",
            "https://www.icloud.com:8443/shortcuts/\(id)",
            "javascript:alert(1)",
            "shortcuts://run-shortcut?name=Totem",
            "ftp://www.icloud.com/shortcuts/\(id)",
            "https://www.icloud.com/shortcuts/\(id) https://www.icloud.com/shortcuts/\(id)",
            "https://www.icloud.com/shortcuts/1a2b-3c4d-5e6f-7081-92a3",
            "https://www.icloud.com/shortcuts/\(String(repeating: "a", count: 65))",
        ] {
            #expect(ShortcutLinkRules.parse(text) == .invalid, "\(text)")
        }
    }
}

struct ShortcutSettingsTests {
    let link = "https://www.icloud.com/shortcuts/00000000000000000000000000000004"

    @Test func storesValidLinksAndRemovesTheOthers() {
        var settings = ShortcutSettings()
        #expect(settings.setLink("icloud.com/shortcuts/00000000000000000000000000000004", for: "mot") == .valid(URL(string: link)!))
        #expect(settings.link(for: "mot")?.absoluteString == link)
        #expect(settings.setLink("https://exemple.fr", for: "mot") == .invalid)
        #expect(settings.link(for: "mot") == nil)
        settings.setLink(link, for: "mot")
        #expect(settings.setLink("", for: "mot") == .empty)
        #expect(settings.link(for: "mot") == nil)
    }

    @Test func decodingDropsUnreadableLinks() throws {
        let json = """
        {"links": {"mot": "\(link)", "courses": "https://evil.example/x"}}
        """
        let decoded = try JSONDecoder().decode(ShortcutSettings.self, from: Data(json.utf8))
        #expect(decoded.links == ["mot": link])
    }

    @Test func oldSettingsWithoutShortcutsStillDecode() throws {
        let settings = try JSONDecoder().decode(TotemSettings.self, from: Data("{}".utf8))
        #expect(settings.shortcuts == ShortcutSettings())
        let garbled = try JSONDecoder().decode(TotemSettings.self, from: Data(#"{"shortcuts": "oui"}"#.utf8))
        #expect(garbled.shortcuts == ShortcutSettings())
    }

    @Test func roundTripsThroughTheLocalStore() throws {
        var settings = TotemSettings()
        settings.shortcuts.setLink(link, for: "mot")
        let store = InMemoryLocalStore()
        try store.save(settings, key: "settings")
        #expect(store.load(TotemSettings.self, key: "settings")?.shortcuts.link(for: "mot")?.absoluteString == link)
    }
}

struct ShortcutCatalogTests {
    @Test func catalogListsTheShortcutsOfTheGuideWithUniqueIds() {
        let ids = ShortcutCatalog.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ids.contains(ShortcutCatalog.wakeAlarmsID))
        let names = ShortcutCatalog.all.map(\.name)
        for name in ["Totem Arrivée", "Totem Départ", "Totem Éteindre", "Mot pour Totem", "Ajouter aux courses", "Réveils de demain"] {
            #expect(names.contains(name), "\(name)")
        }
        #expect(ShortcutCatalog.all.allSatisfy { $0.link == nil && !$0.summary.isEmpty && $0.summary.count <= 160 })
    }

    @Test func resolvedAttachesTheStoredLinksInCatalogOrder() {
        var settings = ShortcutSettings()
        settings.setLink("https://www.icloud.com/shortcuts/00000000000000000000000000000004", for: "mot")
        let resolved = ShortcutCatalog.resolved(settings)
        #expect(resolved.map(\.id) == ShortcutCatalog.all.map(\.id))
        #expect(resolved.filter { $0.link != nil }.map(\.id) == ["mot"])
    }

    @Test func allOffShortcutTakesTheConfiguredName() {
        var settings = TotemSettings()
        #expect(ShortcutCatalog.resolved(settings).first { $0.id == ShortcutCatalog.allOffID }?.name == "Totem Éteindre")
        settings.screens.allOffShortcutName = "Maison noire"
        #expect(ShortcutCatalog.resolved(settings).first { $0.id == ShortcutCatalog.allOffID }?.name == "Maison noire")
        settings.screens.allOffShortcutName = "  "
        #expect(ShortcutCatalog.resolved(settings).first { $0.id == ShortcutCatalog.allOffID }?.name == "Totem Éteindre")
    }
}

struct ShortcutPushRulesTests {
    func allLinked() -> [IPhoneShortcut] {
        var settings = ShortcutSettings()
        for (index, shortcut) in ShortcutCatalog.all.enumerated() {
            settings.setLink("https://www.icloud.com/shortcuts/" + String(repeating: "f", count: 31) + String(index), for: shortcut.id)
        }
        return ShortcutCatalog.resolved(settings)
    }

    @Test func withoutLinksTheMessageClearsThePWAList() throws {
        let message = ShortcutPushRules.message(for: ShortcutCatalog.all)
        #expect(message.shortcuts == [])
        #expect(message.body == "Liste des raccourcis vidée.")
        let json = try #require(try JSONSerialization.jsonObject(with: WebPushPayload.encode(message)) as? [String: Any])
        #expect((json["shortcuts"] as? [Any])?.isEmpty == true)
    }

    @Test func messageCarriesOnlyTheLinkedShortcuts() throws {
        var settings = ShortcutSettings()
        settings.setLink("https://www.icloud.com/shortcuts/00000000000000000000000000000004", for: "mot")
        let message = ShortcutPushRules.message(for: ShortcutCatalog.resolved(settings))
        #expect(message.title == "Raccourcis Totem")
        #expect(message.body == "1 raccourci à ajouter. Touche pour les ajouter.")
        #expect(message.tag == "raccourcis")
        #expect(message.shortcuts?.map(\.name) == ["Mot pour Totem"])
        #expect(message.actions.isEmpty)
    }

    @Test func theWholeCatalogFitsInOneWebPush() throws {
        let message = ShortcutPushRules.message(for: allLinked())
        #expect(message.body.hasPrefix("6 raccourcis à ajouter"))
        let data = try WebPushPayload.encode(message)
        #expect(data.count <= WebPushEncryption.maxPlaintextLength)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let shortcuts = try #require(json["shortcuts"] as? [[String: String]])
        #expect(shortcuts.count == ShortcutCatalog.all.count)
        #expect(json["body"] as? String == message.body)
    }

    @Test func ordinaryMessagesHaveNoShortcutsField() throws {
        let data = try WebPushPayload.encode(PushMessage(title: "T", body: "B"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["shortcuts"] == nil)
    }

    /// Même JSON que `shortcutsFixture` dans `pwa/tests/lib.test.mjs` : la PWA lit ce que l'iPad écrit.
    @Test func payloadMatchesTheFixtureReadByThePWA() throws {
        let message = PushMessage(title: "Raccourcis Totem", body: "1 raccourci à ajouter.", tag: "raccourcis",
                                  shortcuts: [PushShortcut(name: "Mot pour Totem",
                                                           url: URL(string: "https://www.icloud.com/shortcuts/00000000000000000000000000000004")!,
                                                           summary: "Affiche un mot.")])
        let json = String(decoding: try WebPushPayload.encode(message), as: UTF8.self)
        #expect(json == #"{"actions":[],"body":"1 raccourci à ajouter.","shortcuts":[{"description":"Affiche un mot.","name":"Mot pour Totem","url":"https://www.icloud.com/shortcuts/00000000000000000000000000000004"}],"tag":"raccourcis","title":"Raccourcis Totem"}"#)
    }
}
