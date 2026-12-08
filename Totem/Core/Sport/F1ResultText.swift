import Foundation

/// Dernière colonne d'une ligne de résultat de course.
enum F1ResultText {
    /// Le code de position (R, W, D) passe avant le statut : Jolpica classe « R » un pilote arrêté
    /// avant la fin même quand son statut vaut `Lapped`.
    static func value(_ entry: F1ResultEntry, leaderLaps: Int?) -> String {
        switch entry.positionText {
        case "R": return "Abandon"
        case "W": return "Non partant"
        case "D": return "Disqualifié"
        default: break
        }
        switch entry.status {
        case "Finished": return entry.time ?? "Arrivé"
        case "Lapped":
            guard let leaderLaps, let laps = entry.laps, leaderLaps > laps else { return "Doublé" }
            return lapsBehind(leaderLaps - laps)
        case "Retired": return "Abandon"
        case "Did not start", "Withdrew": return "Non partant"
        case "Disqualified": return "Disqualifié"
        default:
            return plusLaps(entry.status).map(lapsBehind) ?? entry.status
        }
    }

    static func lapsBehind(_ count: Int) -> String {
        count == 1 ? "À un tour" : "À \(count) tours"
    }

    /// « +1 Lap », « +3 Laps » des saisons d'avant 2025.
    private static func plusLaps(_ status: String) -> Int? {
        guard status.hasPrefix("+") else { return nil }
        let parts = status.dropFirst().split(separator: " ")
        guard parts.count == 2, parts[1] == "Lap" || parts[1] == "Laps" else { return nil }
        return Int(parts[0])
    }
}
