import Foundation
import Testing
@testable import Totem

struct CommandRulesTests {
    let now = iso("2026-12-06T21:00:00Z")

    func command(_ action: String, _ params: [String: JSONValue] = [:], age: TimeInterval = 5) -> RemoteCommand {
        RemoteCommand(id: UUID(), action: action, params: params, status: .pending, result: nil, source: "claude",
                      createdAt: now.addingTimeInterval(-age))
    }

    func decision(_ action: String, _ params: [String: JSONValue] = [:]) -> CommandDecision {
        CommandRules.evaluate(command(action, params), now: now)
    }

    @Test func whitelistIsExactlyTheV1List() {
        #expect(CommandRules.allowedActions == ["scene.activate", "room.set", "all.off", "music.play", "music.pause", "music.next", "mode.activate"])
    }

    @Test func validCommands() {
        #expect(decision("scene.activate", ["scene": .string("Cinéma"), "room": .string("Salon")])
            == .execute(.activateScene(scene: "Cinéma", room: "Salon")))
        #expect(decision("scene.activate", ["scene": .string(" Lecture "), "room": .null]) == .execute(.activateScene(scene: "Lecture", room: nil)))
        #expect(decision("room.set", ["room": .string("Cuisine"), "on": .bool(true), "brightness": .number(40)])
            == .execute(.setRoom(room: "Cuisine", on: true, brightness: 40)))
        #expect(decision("room.set", ["room": .string("Cuisine"), "brightness": .number(1)]) == .execute(.setRoom(room: "Cuisine", on: nil, brightness: 1)))
        #expect(decision("room.set", ["room": .string("Cuisine"), "on": .bool(false)]) == .execute(.setRoom(room: "Cuisine", on: false, brightness: nil)))
        #expect(decision("all.off") == .execute(.allOff))
        #expect(decision("music.play") == .execute(.music(.play)))
        #expect(decision("music.pause") == .execute(.music(.pause)))
        #expect(decision("music.next") == .execute(.music(.next)))
        #expect(decision("mode.activate", ["mode": .string("cinema")]) == .execute(.activateMode(.cinema)))
        #expect(decision("mode.activate", ["mode": .string("bonne-nuit")]) == .execute(.activateMode(.goodNight)))
        #expect(decision("mode.activate", ["mode": .string("invite")]) == .execute(.activateMode(.guest)))
    }

    /// Liste typée à part : Swift 6.4 ne déduit plus le type du tableau littéral dans `@Test(arguments:)`
    /// en un temps raisonnable.
    static let rejectionCases: [(String, [String: JSONValue], String)] = [
        ("door.open", [:], "Action non autorisée : door.open."),
        ("music.previous", [:], "Action non autorisée : music.previous."),
        ("scene.activate", [:], "Paramètre manquant : scene."),
        ("scene.activate", ["scene": .string("Cinéma"), "color": .string("rouge")], "Paramètre inconnu : color."),
        ("scene.activate", ["scene": .number(3)], "Paramètre invalide : scene (texte de 1 à 80 caractères)."),
        ("scene.activate", ["scene": .string("   ")], "Paramètre invalide : scene (texte de 1 à 80 caractères)."),
        ("room.set", ["room": .string("Salon")], "Paramètre manquant : on ou brightness."),
        ("room.set", ["room": .string("Salon"), "brightness": .number(0)], "Paramètre invalide : brightness (entier de 1 à 100)."),
        ("room.set", ["room": .string("Salon"), "brightness": .number(101)], "Paramètre invalide : brightness (entier de 1 à 100)."),
        ("room.set", ["room": .string("Salon"), "brightness": .number(40.5)], "Paramètre invalide : brightness (entier de 1 à 100)."),
        ("room.set", ["room": .string("Salon"), "brightness": .string("40")], "Paramètre invalide : brightness (entier de 1 à 100)."),
        ("room.set", ["room": .string("Salon"), "brightness": .number(1e300)], "Paramètre invalide : brightness (entier de 1 à 100)."),
        ("room.set", ["room": .string("Salon"), "on": .string("true")], "Paramètre invalide : on (true ou false)."),
        ("room.set", ["room": .string("Salon"), "on": .bool(false), "brightness": .number(30)],
         "Paramètres contradictoires : brightness avec on à false."),
        ("all.off", ["room": .string("Salon")], "Paramètre inconnu : room."),
        ("mode.activate", ["mode": .string("fete")], "Paramètre invalide : mode (cinema, bonne-nuit ou invite)."),
    ]

    @Test(arguments: rejectionCases)
    func rejections(action: String, params: [String: JSONValue], message: String) {
        #expect(decision(action, params) == .reject(message))
    }

    @Test func expiresAfterTenMinutesWithOneMinuteOfTolerance() {
        #expect(CommandRules.evaluate(command("all.off", age: 600), now: now) == .execute(.allOff))
        #expect(CommandRules.evaluate(command("all.off", age: 659), now: now) == .execute(.allOff))
        guard case .expire = CommandRules.evaluate(command("all.off", age: 661), now: now) else {
            Issue.record("Une commande de 11 minutes doit expirer")
            return
        }
        // Horloge de l'iPad en retard sur le serveur : la commande semble venir du futur.
        #expect(CommandRules.evaluate(command("all.off", age: -45), now: now) == .execute(.allOff))
    }

    @Test func rejectionWinsOverExpiry() {
        #expect(CommandRules.evaluate(command("door.open", age: 3600), now: now) == .reject("Action non autorisée : door.open."))
    }

    @Test func successMessagesAreShortFrench() {
        #expect(ParsedCommand.activateScene(scene: "Cinéma", room: "Salon").successMessage == "Scène Cinéma activée, pièce Salon.")
        #expect(ParsedCommand.setRoom(room: "Salon", on: false, brightness: nil).successMessage == "Pièce Salon éteinte.")
        #expect(ParsedCommand.setRoom(room: "Salon", on: nil, brightness: 40).successMessage == "Pièce Salon allumée à 40 %.")
        #expect(ParsedCommand.setRoom(room: "Salon", on: true, brightness: nil).successMessage == "Pièce Salon allumée.")
        #expect(ParsedCommand.allOff.successMessage == "Tout est éteint.")
        #expect(ParsedCommand.activateMode(.goodNight).successMessage == "Mode Bonne nuit activé.")
    }
}

struct PresenceTrackerTests {
    let start = iso("2026-12-06T18:00:00Z")

    func event(_ kind: PresenceKind, minutes: Double, id: UUID = UUID()) -> PresenceEvent {
        PresenceEvent(id: id, kind: kind, source: .wifi, createdAt: start.addingTimeInterval(minutes * 60))
    }

    @Test func initialStateComesFromTheLatestEvent() {
        let tracker = PresenceTracker(history: [event(.leave, minutes: 5), event(.arrive, minutes: 0)])
        #expect(tracker.state == .absent)
        #expect(PresenceTracker(history: []).state == .unknown)
    }

    @Test func onlyRealChangesEmitTransitions() {
        var tracker = PresenceTracker(history: [event(.arrive, minutes: 0)])
        #expect(tracker.apply(event(.arrive, minutes: 1)) == nil)
        let leave = event(.leave, minutes: 2)
        #expect(tracker.apply(leave) == PresenceTransition(from: .present, to: .absent, event: leave))
        #expect(tracker.state == .absent)
        #expect(tracker.apply(event(.leave, minutes: 3)) == nil)
        #expect(tracker.lastEvent?.createdAt == start.addingTimeInterval(180))
    }

    @Test func duplicatesAndStaleEventsAreIgnored() {
        var tracker = PresenceTracker()
        let arrive = event(.arrive, minutes: 10)
        #expect(tracker.apply(arrive)?.to == .present)
        #expect(tracker.apply(arrive) == nil)
        #expect(tracker.apply(event(.leave, minutes: 5)) == nil)
        #expect(tracker.state == .present)
    }
}
