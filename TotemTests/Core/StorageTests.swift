import Foundation
import Testing
@testable import Totem

struct StorageTests {
    @Test func settingsSurviveMissingKeys() throws {
        let json = #"{"hue":{"bridgeHost":"192.168.1.20"},"weather":{"placeName":"Ailleurs"},"inconnu":1}"#
        let settings = try JSONCoding.decoder.decode(TotemSettings.self, from: Data(json.utf8))
        #expect(settings.hue.bridgeHost == "192.168.1.20")
        #expect(settings.weather.placeName == "Ailleurs")
        #expect(settings.weather.coordinates == .defaultHome)
        #expect(settings.bins.rules.count == 2)
        #expect(settings.automations.morningOn == WallClock(hour: 8, minute: 40))
        #expect(settings.style.themeId == "maison")
    }

    @Test func settingsRoundTrip() throws {
        var settings = TotemSettings()
        settings.music.airplayReceiverName = "MacBook"
        settings.demo.modes[ServiceDomain.hue.rawValue] = .live
        let data = try JSONCoding.encoder.encode(settings)
        let decoded = try JSONCoding.decoder.decode(TotemSettings.self, from: data)
        #expect(decoded == settings)
    }

    @Test @MainActor func settingsStorePersists() {
        let store = InMemoryLocalStore()
        let first = SettingsStore(store: store)
        first.value.energy.pricePerKWh = 0.25
        let second = SettingsStore(store: store)
        #expect(second.value.energy.pricePerKWh == 0.25)
    }

    @Test func fileStoreRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileLocalStore(directory: directory)
        #expect(store.load([String].self, key: "liste") == nil)
        try store.save(["a", "b"], key: "liste")
        #expect(store.load([String].self, key: "liste") == ["a", "b"])
        store.remove(key: "liste")
        #expect(store.load([String].self, key: "liste") == nil)
    }

    @Test func keychainRoundTrip() throws {
        let keychain = KeychainStore(service: "fr.piegelin.totem.tests")
        let key = SecretKey(rawValue: "test.\(UUID().uuidString)")
        try keychain.set("secret", for: key)
        #expect(keychain.string(for: key) == "secret")
        try keychain.set("autre", for: key)
        #expect(keychain.string(for: key) == "autre")
        try keychain.set(nil, for: key)
        #expect(keychain.string(for: key) == nil)
    }
}
