import Foundation
import Testing
@testable import Totem

/// Migration unique des réglages enregistrés (décision 027) : la luminosité qui suit le soleil est coupée.
struct SettingsMigrationTests {
    @Test func freshSettingsLeaveTheBrightnessAlone() {
        let settings = TotemSettings()
        #expect(settings.version == TotemSettingsMigration.currentVersion)
        #expect(!settings.automations.screenBrightnessEnabled)
    }

    @Test func savedSettingsWithoutVersionAreVersionZero() throws {
        let json = #"{"automations":{"screenBrightnessEnabled":true}}"#
        let settings = try JSONCoding.decoder.decode(TotemSettings.self, from: Data(json.utf8))
        #expect(settings.version == 0)
        #expect(settings.automations.screenBrightnessEnabled)
    }

    @Test func migrationTurnsTheBrightnessOffOnce() throws {
        let json = #"{"automations":{"screenBrightnessEnabled":true,"nightBrightness":0.3}}"#
        var settings = try JSONCoding.decoder.decode(TotemSettings.self, from: Data(json.utf8))
        #expect(TotemSettingsMigration.migrate(&settings))
        #expect(!settings.automations.screenBrightnessEnabled)
        #expect(settings.automations.nightBrightness == 0.3)
        #expect(settings.version == TotemSettingsMigration.currentVersion)
        // Rallumée à la main ensuite, elle le reste.
        settings.automations.screenBrightnessEnabled = true
        #expect(!TotemSettingsMigration.migrate(&settings))
        #expect(settings.automations.screenBrightnessEnabled)
    }

    @MainActor @Test func theStoreMigratesAndSavesOnLoad() throws {
        let store = InMemoryLocalStore()
        let json = #"{"automations":{"screenBrightnessEnabled":true},"music":{"airplayReceiverName":"MacBook"}}"#
        try store.save(try JSONCoding.decoder.decode(TotemSettings.self, from: Data(json.utf8)), key: "settings")
        let first = SettingsStore(store: store)
        #expect(!first.value.automations.screenBrightnessEnabled)
        #expect(first.value.music.airplayReceiverName == "MacBook")
        let saved = try #require(store.load(TotemSettings.self, key: "settings"))
        #expect(saved.version == TotemSettingsMigration.currentVersion)
        #expect(!saved.automations.screenBrightnessEnabled)

        first.value.automations.screenBrightnessEnabled = true
        let second = SettingsStore(store: store)
        #expect(second.value.automations.screenBrightnessEnabled)
    }

    /// Bloc illisible (type faux, version absurde) : la migration passe, et le pont Hue enregistré reste.
    @MainActor @Test func corruptedSettingsKeepTheHueBridge() throws {
        let store = InMemoryLocalStore()
        let json = #"""
        {"version":"un","automations":{"screenBrightnessEnabled":"oui","dayBrightness":[]},
         "hue":{"bridgeHost":"192.168.1.20","bridgeId":"ecb5fa","homeRoomIds":["1","4"]},"music":42}
        """#
        try store.save(try JSONCoding.decoder.decode(TotemSettings.self, from: Data(json.utf8)), key: "settings")
        let settings = SettingsStore(store: store)
        #expect(settings.value.version == TotemSettingsMigration.currentVersion)
        #expect(!settings.value.automations.screenBrightnessEnabled)
        #expect(settings.value.hue.bridgeHost == "192.168.1.20")
        #expect(settings.value.hue.bridgeId == "ecb5fa")
        #expect(settings.value.hue.homeRoomIds == ["1", "4"])
        let saved = try #require(store.load(TotemSettings.self, key: "settings"))
        #expect(saved.hue == settings.value.hue)
    }
}
