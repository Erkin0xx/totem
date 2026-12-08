import Foundation

// Jolpica F1 (https://api.jolpi.ca/ergast/f1/), successeur d'Ergast, relu le 8 décembre 2026 :
// - Sans clé ni inscription. Limites sans jeton : 4 requêtes par seconde, 500 par heure ; elles
//   « baisseront à l'avenir ». Mettre en cache est conseillé. Réponses servies avec
//   `cache-control: max-age=600`.
// - Mêmes routes et même JSON qu'Ergast (`MRData`), nombres en texte. `limit` vaut 30 par défaut,
//   100 au plus.
// - Routes utilisées : `current/` (calendrier, séances en UTC : `date` et `time` en « 04:00:00Z »),
//   `<saison>/` (saison suivante), `<saison>/driverstandings/`, `<saison>/constructorstandings/`,
//   `<saison>/<manche>/results/`, `<saison>/<manche>/qualifying/`. Une manche pas encore courue
//   répond `Races: []`.
// - Séances : `FirstPractice`, `SecondPractice`, `ThirdPractice`, `SprintQualifying` (ou
//   `SprintShootout` en 2023), `Sprint`, `Qualifying`, et la course au niveau de la manche.

enum JolpicaError: Error, Equatable, Sendable {
    case unreadable
}

private struct MRResponse<Table: Decodable>: Decodable {
    struct Body: Decodable {
        var RaceTable: Table?
        var StandingsTable: Table?
    }

    var MRData: Body
}

private struct JRaceTable: Decodable {
    var season: String?
    var Races: [JRace]
}

private struct JSessionTime: Decodable {
    var date: String
    var time: String?
}

private struct JLocation: Decodable {
    var locality: String?
    var country: String?
}

private struct JCircuit: Decodable {
    var circuitName: String?
    var Location: JLocation?
}

private struct JDriver: Decodable {
    var code: String?
    var permanentNumber: String?
    var givenName: String
    var familyName: String

    var model: F1Driver {
        F1Driver(code: code, givenName: givenName, familyName: familyName, number: permanentNumber)
    }
}

private struct JConstructor: Decodable {
    var name: String
}

private struct JTime: Decodable {
    var time: String?
}

private struct JResult: Decodable {
    var position: String
    var positionText: String?
    var points: String?
    var Driver: JDriver
    var Constructor: JConstructor?
    var status: String?
    var laps: String?
    var Time: JTime?
}

private struct JQualifying: Decodable {
    var position: String
    var Driver: JDriver
    var Constructor: JConstructor?
    var Q1: String?
    var Q2: String?
    var Q3: String?
}

private struct JRace: Decodable {
    var season: String
    var round: String
    var raceName: String
    var Circuit: JCircuit?
    var date: String
    var time: String?
    var FirstPractice: JSessionTime?
    var SecondPractice: JSessionTime?
    var ThirdPractice: JSessionTime?
    var SprintQualifying: JSessionTime?
    var SprintShootout: JSessionTime?
    var Sprint: JSessionTime?
    var Qualifying: JSessionTime?
    var Results: [JResult]?
    var QualifyingResults: [JQualifying]?
}

private struct JStandingsTable: Decodable {
    var season: String?
    var round: String?
    var StandingsLists: [JStandingsList]
}

private struct JStandingsList: Decodable {
    var season: String
    var round: String
    var DriverStandings: [JDriverStanding]?
    var ConstructorStandings: [JConstructorStanding]?
}

private struct JDriverStanding: Decodable {
    var position: String?
    var positionText: String?
    var points: String
    var wins: String
    var Driver: JDriver
    var Constructors: [JConstructor]?
}

private struct JConstructorStanding: Decodable {
    var position: String?
    var positionText: String?
    var points: String
    var wins: String
    var Constructor: JConstructor
}

enum JolpicaParser {
    /// Instant UTC d'une séance. Sans heure (vieilles saisons) : minuit UTC, `hasTime` faux.
    static func instant(date: String, time: String?) -> (Date, Bool)? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        guard let time, !time.isEmpty else {
            return formatter.date(from: "\(date)T00:00:00Z").map { ($0, false) }
        }
        let zoned = time.hasSuffix("Z") || time.contains("+") ? time : "\(time)Z"
        return formatter.date(from: "\(date)T\(zoned)").map { ($0, true) }
    }

    static func calendar(_ data: Data) throws(JolpicaError) -> F1Calendar {
        guard let table = decode(MRResponse<JRaceTable>.self, data)?.MRData.RaceTable else { throw .unreadable }
        let races = table.Races.compactMap(race)
        let season = Int(table.season ?? "") ?? races.first?.season ?? 0
        return F1Calendar(season: season, races: races.sorted { $0.round < $1.round })
    }

    static func driverStandings(_ data: Data) throws(JolpicaError) -> F1DriverTable? {
        guard let table = decode(MRResponse<JStandingsTable>.self, data)?.MRData.StandingsTable else { throw .unreadable }
        guard let list = table.StandingsLists.first, let rows = list.DriverStandings, !rows.isEmpty else { return nil }
        let entries = rows.enumerated().map { index, row in
            F1DriverStanding(
                position: Int(row.position ?? "") ?? index + 1,
                points: Double(row.points) ?? 0,
                wins: Int(row.wins) ?? 0,
                driver: row.Driver.model,
                team: row.Constructors?.last?.name ?? ""
            )
        }
        return F1DriverTable(season: Int(list.season) ?? 0, round: Int(list.round) ?? 0, entries: entries)
    }

    static func constructorStandings(_ data: Data) throws(JolpicaError) -> F1ConstructorTable? {
        guard let table = decode(MRResponse<JStandingsTable>.self, data)?.MRData.StandingsTable else { throw .unreadable }
        guard let list = table.StandingsLists.first, let rows = list.ConstructorStandings, !rows.isEmpty else { return nil }
        let entries = rows.enumerated().map { index, row in
            F1ConstructorStanding(
                position: Int(row.position ?? "") ?? index + 1,
                points: Double(row.points) ?? 0,
                wins: Int(row.wins) ?? 0,
                name: row.Constructor.name
            )
        }
        return F1ConstructorTable(season: Int(list.season) ?? 0, round: Int(list.round) ?? 0, entries: entries)
    }

    /// Résultat d'une manche ; nil tant qu'il n'est pas publié.
    static func raceResult(_ data: Data) throws(JolpicaError) -> F1RaceResult? {
        guard let table = decode(MRResponse<JRaceTable>.self, data)?.MRData.RaceTable else { throw .unreadable }
        guard let race = table.Races.first, let results = race.Results, !results.isEmpty else { return nil }
        let entries = results.enumerated().map { index, row in
            F1ResultEntry(
                position: Int(row.position) ?? index + 1,
                positionText: row.positionText ?? row.position,
                driver: row.Driver.model,
                team: row.Constructor?.name ?? "",
                points: Double(row.points ?? "") ?? 0,
                status: row.status ?? "",
                time: row.Time?.time,
                laps: row.laps.flatMap { Int($0) }
            )
        }
        return F1RaceResult(season: Int(race.season) ?? 0, round: Int(race.round) ?? 0, raceName: race.raceName,
                            entries: entries.sorted { $0.position < $1.position })
    }

    static func qualifying(_ data: Data) throws(JolpicaError) -> F1QualifyingResult? {
        guard let table = decode(MRResponse<JRaceTable>.self, data)?.MRData.RaceTable else { throw .unreadable }
        guard let race = table.Races.first, let results = race.QualifyingResults, !results.isEmpty else { return nil }
        let entries = results.enumerated().map { index, row in
            F1QualifyingEntry(
                position: Int(row.position) ?? index + 1,
                driver: row.Driver.model,
                team: row.Constructor?.name ?? "",
                best: [row.Q3, row.Q2, row.Q1].compactMap { $0 }.first { !$0.isEmpty }
            )
        }
        return F1QualifyingResult(season: Int(race.season) ?? 0, round: Int(race.round) ?? 0, raceName: race.raceName,
                                  entries: entries.sorted { $0.position < $1.position })
    }

    private static func race(_ raw: JRace) -> F1Race? {
        guard let season = Int(raw.season), let round = Int(raw.round) else { return nil }
        var sessions: [F1Session] = []
        func add(_ kind: F1SessionKind, _ time: JSessionTime?) {
            guard let time, let parsed = instant(date: time.date, time: time.time) else { return }
            sessions.append(F1Session(kind: kind, start: parsed.0, hasTime: parsed.1))
        }
        add(.firstPractice, raw.FirstPractice)
        add(.secondPractice, raw.SecondPractice)
        add(.thirdPractice, raw.ThirdPractice)
        add(.sprintQualifying, raw.SprintQualifying ?? raw.SprintShootout)
        add(.sprint, raw.Sprint)
        add(.qualifying, raw.Qualifying)
        add(.race, JSessionTime(date: raw.date, time: raw.time))
        guard sessions.contains(where: { $0.kind == .race }) else { return nil }
        return F1Race(
            season: season,
            round: round,
            name: raw.raceName,
            circuit: raw.Circuit?.circuitName ?? "",
            locality: raw.Circuit?.Location?.locality ?? "",
            country: raw.Circuit?.Location?.country ?? "",
            sessions: sessions.sorted { $0.start < $1.start }
        )
    }

    private static func decode<Value: Decodable>(_ type: Value.Type, _ data: Data) -> Value? {
        try? JSONDecoder().decode(type, from: data)
    }
}
