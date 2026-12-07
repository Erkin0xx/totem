import Foundation

/// Commande de la liste blanche V1, paramètres vérifiés.
enum ParsedCommand: Hashable, Sendable {
    case activateScene(scene: String, room: String?)
    case setRoom(room: String, on: Bool?, brightness: Int?)
    case allOff
    case music(MusicAction)
    case activateMode(HouseMode)

    /// Résultat court en français, écrit dans `commands.result` après succès.
    var successMessage: String {
        switch self {
        case .activateScene(let scene, let room?): "Scène \(scene) activée, pièce \(room)."
        case .activateScene(let scene, nil): "Scène \(scene) activée."
        case .setRoom(let room, false, _): "Pièce \(room) éteinte."
        case .setRoom(let room, _, let brightness?): "Pièce \(room) allumée à \(brightness) %."
        case .setRoom(let room, _, nil): "Pièce \(room) allumée."
        case .allOff: "Tout est éteint."
        case .music(.play): "Lecture lancée."
        case .music(.pause): "Musique en pause."
        case .music(.next): "Piste suivante."
        case .music(.previous): "Piste précédente."
        case .activateMode(let mode): "Mode \(mode.label) activé."
        }
    }
}

enum CommandDecision: Hashable, Sendable {
    case execute(ParsedCommand)
    /// Action hors liste blanche ou paramètres invalides : statut `rejected`.
    case reject(String)
    /// Plus de 10 minutes après `created_at` (heure serveur) : statut `expired`.
    case expire(String)
}

/// Règles des commandes de Claude (CDC §5.9, docs/commandes-claude.md).
enum CommandRules {
    static let allowedActions: [String] = [
        "scene.activate", "room.set", "all.off", "music.play", "music.pause", "music.next", "mode.activate",
    ]
    static let maxAge: TimeInterval = 10 * 60
    /// Tolérance sur l'horloge de l'iPad, qui peut différer de celle du serveur.
    static let clockTolerance: TimeInterval = 60
    static let nameMax = 80

    static func evaluate(_ command: RemoteCommand, now: Date) -> CommandDecision {
        let parsed: ParsedCommand
        switch parse(action: command.action, params: command.params) {
        case .success(let value): parsed = value
        case .failure(let rejection): return .reject(rejection.message)
        }
        let age = now.timeIntervalSince(command.createdAt)
        guard age <= maxAge + clockTolerance else {
            return .expire("Commande expirée : reçue \(Int(exactly: (age / 60).rounded(.down)) ?? 0) min après sa création, limite 10 min.")
        }
        return .execute(parsed)
    }

    static func parse(action: String, params: [String: JSONValue]) -> Result<ParsedCommand, CommandRejection> {
        do {
            let reader = ParamsReader(params)
            let command: ParsedCommand
            switch action {
            case "scene.activate":
                try reader.allow(["scene", "room"])
                command = .activateScene(scene: try reader.name("scene"), room: try reader.optionalName("room"))
            case "room.set":
                try reader.allow(["room", "on", "brightness"])
                let room = try reader.name("room")
                let on = try reader.optionalBool("on")
                let brightness = try reader.optionalInt("brightness", range: 1...100)
                guard on != nil || brightness != nil else { throw CommandRejection(message: "Paramètre manquant : on ou brightness.") }
                if on == false, brightness != nil {
                    throw CommandRejection(message: "Paramètres contradictoires : brightness avec on à false.")
                }
                command = .setRoom(room: room, on: on, brightness: brightness)
            case "all.off":
                try reader.allow([])
                command = .allOff
            case "music.play", "music.pause", "music.next":
                try reader.allow([])
                command = .music(action == "music.play" ? .play : action == "music.pause" ? .pause : .next)
            case "mode.activate":
                try reader.allow(["mode"])
                let raw = try reader.name("mode")
                guard let mode = HouseMode(rawValue: raw) else {
                    throw CommandRejection(message: "Paramètre invalide : mode (cinema, bonne-nuit ou invite).")
                }
                command = .activateMode(mode)
            default:
                throw CommandRejection(message: "Action non autorisée : \(String(action.prefix(64))).")
            }
            return .success(command)
        } catch let rejection as CommandRejection {
            return .failure(rejection)
        } catch {
            return .failure(CommandRejection(message: "Paramètres illisibles."))
        }
    }
}

struct CommandRejection: Error, Hashable, Sendable {
    var message: String
}

/// Lecture stricte des paramètres : clé inconnue, type faux ou valeur hors bornes refusés.
/// Une clé à `null` vaut une clé absente.
private struct ParamsReader {
    let params: [String: JSONValue]

    init(_ params: [String: JSONValue]) {
        self.params = params.filter { $0.value != .null }
    }

    func allow(_ keys: Set<String>) throws {
        if let unknown = params.keys.sorted().first(where: { !keys.contains($0) }) {
            throw CommandRejection(message: "Paramètre inconnu : \(String(unknown.prefix(40))).")
        }
    }

    func name(_ key: String) throws -> String {
        guard let value = try optionalName(key) else { throw CommandRejection(message: "Paramètre manquant : \(key).") }
        return value
    }

    func optionalName(_ key: String) throws -> String? {
        guard let value = params[key] else { return nil }
        guard let text = value.stringValue?.nonEmptyTrimmed, text.count <= CommandRules.nameMax else {
            throw CommandRejection(message: "Paramètre invalide : \(key) (texte de 1 à \(CommandRules.nameMax) caractères).")
        }
        return text
    }

    func optionalBool(_ key: String) throws -> Bool? {
        guard let value = params[key] else { return nil }
        guard let flag = value.boolValue else { throw CommandRejection(message: "Paramètre invalide : \(key) (true ou false).") }
        return flag
    }

    func optionalInt(_ key: String, range: ClosedRange<Int>) throws -> Int? {
        guard let value = params[key] else { return nil }
        guard let number = value.doubleValue, number.rounded() == number,
              number >= Double(range.lowerBound), number <= Double(range.upperBound) else {
            throw CommandRejection(message: "Paramètre invalide : \(key) (entier de \(range.lowerBound) à \(range.upperBound)).")
        }
        return Int(number)
    }
}

extension CommandStatus {
    var label: String {
        switch self {
        case .pending: "En attente"
        case .done: "Exécutée"
        case .rejected: "Refusée"
        case .failed: "Échec"
        case .expired: "Expirée"
        }
    }
}
