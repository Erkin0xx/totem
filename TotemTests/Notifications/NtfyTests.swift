import Foundation
import Testing
@testable import Totem

/// Transport enregistreur : garde les requêtes, renvoie un statut choisi.
final class NtfyRecordingTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [URLRequest] = []
    let status: Int

    init(status: Int = 200) {
        self.status = status
    }

    var requests: [URLRequest] { lock.withLock { stored } }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { stored.append(request) }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data("{}".utf8), response)
    }
}

private func json(_ request: URLRequest) throws -> [String: Any] {
    let body = try #require(request.httpBody)
    return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
}

struct NtfyTopicTests {
    @Test func validTopics() {
        #expect(NtfyTopic.isValid("totem-abc_123"))
        #expect(!NtfyTopic.isValid(""))
        #expect(!NtfyTopic.isValid("avec espace"))
        #expect(!NtfyTopic.isValid("accentué"))
        #expect(!NtfyTopic.isValid("a/b"))
        #expect(!NtfyTopic.isValid(String(repeating: "a", count: 65)))
        #expect(NtfyTopic.isWeak("totem"))
    }

    @Test func generatedTopicIsLongValidAndRandom() {
        let first = NtfyTopic.generate()
        let second = NtfyTopic.generate()
        #expect(NtfyTopic.isValid(first))
        #expect(!NtfyTopic.isWeak(first))
        #expect(first.hasPrefix("totem-"))
        #expect(first != second)
    }
}

struct NtfyRequestTests {
    @Test func publishesJSONOnTheServerRoot() throws {
        let message = PushMessage(title: "Lampes oubliées", body: "Salon, cuisine ; entrée", priority: .high,
                                  tags: ["bulb", "warning"], click: URL(string: "https://example.com/a?b=1&c=2"),
                                  actions: [PushAction(label: "Éteindre, vite ; maintenant", url: URL(string: "shortcuts://run-shortcut?name=Totem%20%C3%89teindre")!)])
        let request = try NtfyRequestBuilder.request(for: message, topic: " totem-sujet-de-test ")
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://ntfy.sh/")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        // Aucun en-tête ntfy : tout est dans le corps, encodé en UTF-8 par JSONEncoder.
        for header in ["Title", "Priority", "Tags", "Click", "Actions", "Authorization"] {
            #expect(request.value(forHTTPHeaderField: header) == nil)
        }
        let body = try json(request)
        #expect(body["topic"] as? String == "totem-sujet-de-test")
        #expect(body["title"] as? String == "Lampes oubliées")
        #expect(body["message"] as? String == "Salon, cuisine ; entrée")
        #expect(body["priority"] as? Int == 4)
        #expect(body["tags"] as? [String] == ["bulb", "warning"])
        #expect(body["click"] as? String == "https://example.com/a?b=1&c=2")
        let actions = try #require(body["actions"] as? [[String: Any]])
        #expect(actions.count == 1)
        #expect(actions[0]["action"] as? String == "view")
        #expect(actions[0]["label"] as? String == "Éteindre, vite ; maintenant")
        #expect(actions[0]["url"] as? String == "shortcuts://run-shortcut?name=Totem%20%C3%89teindre")
        #expect(actions[0]["clear"] as? Bool == true)
        #expect(actions[0]["headers"] == nil)
    }

    @Test func defaultsAreOmitted() throws {
        let request = try NtfyRequestBuilder.request(for: PushMessage(title: "Titre", body: ""), topic: "totem-x")
        let body = try json(request)
        #expect(body["message"] as? String == "Titre")
        #expect(body["priority"] == nil)
        #expect(body["tags"] == nil)
        #expect(body["click"] == nil)
        #expect(body["actions"] == nil)
    }

    @Test func atMostThreeActions() throws {
        let url = URL(string: "https://example.com")!
        let message = PushMessage(title: "T", body: "B", actions: (1...5).map { PushAction(label: "\($0)", url: url) })
        let actions = try json(try NtfyRequestBuilder.request(for: message, topic: "totem-x"))["actions"] as? [[String: Any]]
        #expect(actions?.count == 3)
    }

    @Test func invalidTopicIsRefused() {
        #expect(throws: NtfyError.invalidTopic) {
            try NtfyRequestBuilder.request(for: PushMessage(title: "T", body: "B"), topic: "pas valide")
        }
    }
}

@MainActor
struct LiveNtfyNotifierTests {
    @Test func notConfiguredSendsNothing() async {
        let transport = NtfyRecordingTransport()
        let notifier = LiveNtfyNotifier(secrets: InMemorySecretStore(), http: transport)
        #expect(notifier.health == .notConfigured("Sujet ntfy à saisir dans Réglages, iPhone, Notifications."))
        #expect(!notifier.isConfigured)
        await #expect(throws: NtfyError.notConfigured) {
            try await notifier.send(PushMessage(title: "T", body: "B"))
        }
        #expect(transport.requests.isEmpty)
        #expect(notifier.recentMessages.isEmpty)
    }

    @Test func sendsWithTheTopicFromTheKeychain() async throws {
        let transport = NtfyRecordingTransport()
        let secrets = InMemorySecretStore()
        let notifier = LiveNtfyNotifier(secrets: secrets, http: transport)
        try secrets.set("totem-sujet-de-test", for: .ntfyTopic)
        notifier.reloadConfiguration()
        #expect(notifier.health == .ok)
        #expect(notifier.isConfigured)
        try await notifier.send(PushMessage(title: "Minuteur terminé", body: "Riz : c'est prêt."))
        #expect(transport.requests.count == 1)
        #expect(try json(transport.requests[0])["topic"] as? String == "totem-sujet-de-test")
        #expect(notifier.recentMessages.first?.title == "Minuteur terminé")
    }

    @Test func serverErrorIsReportedAndDegradesHealth() async throws {
        let transport = NtfyRecordingTransport(status: 429)
        let notifier = LiveNtfyNotifier(secrets: InMemorySecretStore([.ntfyTopic: "totem-sujet-de-test"]), http: transport)
        await #expect(throws: HTTPError.status(429, nil)) {
            try await notifier.send(PushMessage(title: "T", body: "B"))
        }
        if case .degraded = notifier.health {} else { Issue.record("santé attendue : degraded") }
        #expect(notifier.recentMessages.isEmpty)
    }

    @Test func invalidTopicIsNotConfigured() {
        let notifier = LiveNtfyNotifier(secrets: InMemorySecretStore([.ntfyTopic: "sujet invalide"]), http: NtfyRecordingTransport())
        if case .notConfigured = notifier.health {} else { Issue.record("santé attendue : notConfigured") }
        #expect(!notifier.isConfigured)
    }
}

struct NotificationMessagesTests {
    func lamp(_ id: String, _ name: String, room: String?, on: Bool = true, reachable: Bool = true) -> Light {
        Light(id: id, name: name, roomId: room.map { "r-\($0)" }, roomName: room, isOn: on, brightness: 50,
              colorHex: nil, mirek: nil, supportsColor: false, supportsTemperature: false, isReachable: reachable)
    }

    @Test func shortcutURLIsPercentEncoded() {
        #expect(NotificationMessages.shortcutURL(named: "Totem Éteindre")?.absoluteString
                == "shortcuts://run-shortcut?name=Totem%20%C3%89teindre")
        #expect(NotificationMessages.shortcutURL(named: "  ") == nil)
    }

    @Test func forgottenLightsGroupsByRoomAndOpensTheShortcut() throws {
        let lights = [
            lamp("1", "Lampadaire", room: "Salon"),
            lamp("2", "Applique", room: "Entrée"),
            lamp("3", "Buffet", room: "Salon"),
            lamp("4", "Plafonnier", room: "Chambre", on: false),
            lamp("5", "Suspension", room: "Cuisine", reachable: false),
            lamp("6", "Prise chargeur", room: "Bureau"),
        ]
        let message = try #require(NotificationMessages.forgottenLights(lights, excluding: ["6"], shortcutName: "Totem Éteindre"))
        #expect(message.title == "Lampes oubliées")
        #expect(message.body == "3 lampes sont restées allumées.\nSalon : Lampadaire, Buffet\nEntrée : Applique")
        #expect(message.priority == .high)
        let url = "shortcuts://run-shortcut?name=Totem%20%C3%89teindre"
        #expect(message.click == nil)
        #expect(message.actions == [PushAction(label: "Éteindre", url: URL(string: url)!, kind: .allOff)])
        #expect(message.tag == "lampes-oubliees")
    }

    @Test func forgottenLightsNeverCarriesASecret() throws {
        let message = try #require(NotificationMessages.forgottenLights([lamp("1", "Lampe", room: nil)], shortcutName: "Totem Éteindre"))
        #expect(message.body.hasSuffix("Sans pièce : Lampe"))
        #expect(message.actions.allSatisfy { $0.url.scheme == "shortcuts" })
        let request = try NtfyRequestBuilder.request(for: message, topic: "totem-x")
        let text = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        #expect(!text.contains("apikey"))
        #expect(!text.contains("token"))
        #expect(!text.contains("supabase"))
    }

    @Test func nothingForgottenGivesNoMessage() {
        #expect(NotificationMessages.forgottenLights([lamp("1", "A", room: "Salon", on: false)], shortcutName: "X") == nil)
        #expect(NotificationMessages.forgottenLights([lamp("6", "Prise", room: "Bureau")], excluding: ["6"], shortcutName: "X") == nil)
    }

    @Test func singleLightIsSingular() throws {
        let message = try #require(NotificationMessages.forgottenLights([lamp("1", "Lampadaire", room: "Salon")], shortcutName: "X"))
        #expect(message.body.hasPrefix("1 lampe est restée allumée."))
    }

    @Test func wazeMessageUsesADecimalPoint() {
        let destination = WazeDestination(name: "Limoges", coordinates: Coordinates(latitude: 45.8336, longitude: 1.2611))
        let message = NotificationMessages.waze(destination)
        #expect(message.title == "Trajet vers Limoges")
        #expect(message.click?.absoluteString == "https://waze.com/ul?ll=45.8336,1.2611&navigate=yes")
    }
}

struct WazeRulesTests {
    @Test func navigationURLFormatsCoordinates() {
        #expect(WazeRules.navigationURL(Coordinates(latitude: 43.5975, longitude: 1.4122)).absoluteString
                == "https://waze.com/ul?ll=43.5975,1.4122&navigate=yes")
        #expect(WazeRules.navigationURL(Coordinates(latitude: -33.8688, longitude: -151.2093)).absoluteString
                == "https://waze.com/ul?ll=-33.8688,-151.2093&navigate=yes")
        #expect(WazeRules.decimal(1.0) == "1")
        #expect(WazeRules.decimal(0.12345678) == "0.123457")
        #expect(WazeRules.decimal(-0.0000001) == "0")
    }

    @Test func parsesFrenchAndEnglishDecimals() {
        #expect(WazeRules.parseCoordinate("43,5975", isLatitude: true) == 43.5975)
        #expect(WazeRules.parseCoordinate(" 1.4122 ", isLatitude: false) == 1.4122)
        #expect(WazeRules.parseCoordinate("91", isLatitude: true) == nil)
        #expect(WazeRules.parseCoordinate("179.9", isLatitude: false) == 179.9)
        #expect(WazeRules.parseCoordinate("abc", isLatitude: true) == nil)
        #expect(WazeRules.parseCoordinate("", isLatitude: true) == nil)
    }

    @Test func parsesAPastedPair() {
        #expect(WazeRules.parsePair("43.5975, 1.4122") == Coordinates(latitude: 43.5975, longitude: 1.4122))
        #expect(WazeRules.parsePair("43,5975; 1,4122") == Coordinates(latitude: 43.5975, longitude: 1.4122))
        #expect(WazeRules.parsePair("43.5975") == nil)
        #expect(WazeRules.parsePair("200, 1") == nil)
    }
}
