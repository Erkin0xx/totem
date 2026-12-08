import Foundation

/// Données de démonstration plausibles, calées sur l'horloge : un match de Toulouse en cours,
/// un Grand Prix ce week-end, classements de fin de saison.
enum SportDemoData {
    static func make(now: Date, time: TimeContext) -> SportCache {
        var cache = SportCache()
        let season = time.calendar.component(.year, from: now)
        let today = time.startOfDay(now)

        func at(_ dayOffset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            time.date(on: time.startOfDay(today, offsetDays: dayOffset), at: WallClock(hour: hour, minute: minute))
        }

        func race(_ round: Int, _ name: String, _ circuit: String, _ locality: String, _ country: String,
                  raceDay: Int, sprint: Bool = false) -> F1Race {
            let sessions: [F1Session] = sprint
                ? [
                    F1Session(kind: .firstPractice, start: at(raceDay - 2, 12, 30)),
                    F1Session(kind: .sprintQualifying, start: at(raceDay - 2, 16, 30)),
                    F1Session(kind: .sprint, start: at(raceDay - 1, 12)),
                    F1Session(kind: .qualifying, start: at(raceDay - 1, 16)),
                    F1Session(kind: .race, start: at(raceDay, 15)),
                ]
                : [
                    F1Session(kind: .firstPractice, start: at(raceDay - 2, 13, 30)),
                    F1Session(kind: .secondPractice, start: at(raceDay - 2, 17)),
                    F1Session(kind: .thirdPractice, start: at(raceDay - 1, 12, 30)),
                    F1Session(kind: .qualifying, start: at(raceDay - 1, 16)),
                    F1Session(kind: .race, start: at(raceDay, 15)),
                ]
            return F1Race(season: season, round: round, name: name, circuit: circuit, locality: locality,
                          country: country, sessions: sessions)
        }

        // Course le dimanche qui vient (aujourd'hui si l'on est dimanche).
        let sunday = Weekday.sunday.rawValue - time.weekday(of: now).rawValue
        cache.calendar = F1Calendar(season: season, races: [
            race(20, "Las Vegas Grand Prix", "Las Vegas Strip Street Circuit", "Las Vegas", "USA", raceDay: sunday - 14),
            race(21, "Qatar Grand Prix", "Losail International Circuit", "Lusail", "Qatar", raceDay: sunday - 7, sprint: true),
            race(22, "Abu Dhabi Grand Prix", "Yas Marina Circuit", "Abu Dhabi", "UAE", raceDay: sunday),
            race(23, "Australian Grand Prix", "Albert Park Grand Prix Circuit", "Melbourne", "Australia", raceDay: sunday + 14),
        ])
        cache.calendarFetchedAt = now

        func driver(_ code: String, _ given: String, _ family: String) -> F1Driver {
            F1Driver(code: code, givenName: given, familyName: family, number: nil)
        }
        let drivers: [(F1Driver, String, Double, Int)] = [
            (driver("ANT", "Andrea Kimi", "Antonelli"), "Mercedes", 417, 10),
            (driver("VER", "Max", "Verstappen"), "Red Bull", 316, 4),
            (driver("RUS", "George", "Russell"), "Mercedes", 282, 3),
            (driver("NOR", "Lando", "Norris"), "McLaren", 274, 3),
            (driver("HAM", "Lewis", "Hamilton"), "Ferrari", 275, 1),
            (driver("LEC", "Charles", "Leclerc"), "Ferrari", 256, 1),
            (driver("PIA", "Oscar", "Piastri"), "McLaren", 182, 0),
            (driver("HAD", "Isack", "Hadjar"), "Red Bull", 126, 0),
            (driver("LAW", "Liam", "Lawson"), "Red Bull", 91, 0),
            (driver("GAS", "Pierre", "Gasly"), "Alpine F1 Team", 52, 0),
        ]
        cache.drivers = F1DriverTable(season: season, round: 21, entries: drivers.enumerated().map { index, row in
            F1DriverStanding(position: index + 1, points: row.2, wins: row.3, driver: row.0, team: row.1)
        })
        let teams: [(String, Double, Int)] = [
            ("Mercedes", 699, 13), ("Ferrari", 531, 2), ("Red Bull", 456, 4), ("McLaren", 456, 3),
            ("RB F1 Team", 112, 0), ("Alpine F1 Team", 85, 0), ("Haas F1 Team", 31, 0), ("Audi", 29, 0),
            ("Williams", 16, 0), ("Aston Martin", 7, 0), ("Cadillac F1 Team", 0, 0),
        ]
        cache.constructors = F1ConstructorTable(season: season, round: 21, entries: teams.enumerated().map { index, row in
            F1ConstructorStanding(position: index + 1, points: row.1, wins: row.2, name: row.0)
        })
        cache.driversFetchedAt = now
        cache.constructorsFetchedAt = now

        let results: [(F1Driver, String, Double, String?)] = [
            (driver("VER", "Max", "Verstappen"), "Red Bull", 25, "1:27:36.635"),
            (driver("PIA", "Oscar", "Piastri"), "McLaren", 18, "+1.672"),
            (driver("ANT", "Andrea Kimi", "Antonelli"), "Mercedes", 15, "+2.315"),
            (driver("RUS", "George", "Russell"), "Mercedes", 12, "+9.533"),
            (driver("NOR", "Lando", "Norris"), "McLaren", 10, "+13.790"),
            (driver("HAM", "Lewis", "Hamilton"), "Ferrari", 8, "+15.802"),
            (driver("LEC", "Charles", "Leclerc"), "Ferrari", 6, "+17.050"),
            (driver("HAD", "Isack", "Hadjar"), "Red Bull", 4, "+23.772"),
            (driver("GAS", "Pierre", "Gasly"), "Alpine F1 Team", 2, "+1:14.443"),
            (driver("BEA", "Oliver", "Bearman"), "Haas F1 Team", 1, "+1:23.174"),
        ]
        cache.raceResult = F1RaceResult(season: season, round: 21, raceName: "Qatar Grand Prix",
                                        entries: results.enumerated().map { index, row in
            F1ResultEntry(position: index + 1, positionText: String(index + 1), driver: row.0, team: row.1,
                          points: row.2, status: "Finished", time: row.3)
        })
        let grid: [(F1Driver, String, String)] = [
            (driver("HAD", "Isack", "Hadjar"), "Red Bull", "1:23.956"),
            (driver("ANT", "Andrea Kimi", "Antonelli"), "Mercedes", "1:24.073"),
            (driver("RUS", "George", "Russell"), "Mercedes", "1:24.160"),
            (driver("VER", "Max", "Verstappen"), "Red Bull", "1:24.164"),
            (driver("PIA", "Oscar", "Piastri"), "McLaren", "1:24.222"),
            (driver("HAM", "Lewis", "Hamilton"), "Ferrari", "1:24.225"),
        ]
        cache.qualifying = F1QualifyingResult(season: season, round: 21, raceName: "Qatar Grand Prix",
                                              entries: grid.enumerated().map { index, row in
            F1QualifyingEntry(position: index + 1, driver: row.0, team: row.1, best: row.2)
        })

        let top14 = RugbyLeagueRef(id: RugbyFollow.top14, name: "Top 14", season: season)
        let championsCup = RugbyLeagueRef(id: 54, name: "European Rugby Champions Cup", season: season)
        func team(_ id: Int) -> RugbyTeamRef { RugbyTeamRef(id: id, name: RugbyNames.team(id: id, fallback: "")) }
        func game(_ id: Int, _ kickoff: Date, _ league: RugbyLeagueRef, _ home: Int, _ away: Int,
                  _ status: String, _ score: (Int, Int)?) -> RugbyGame {
            RugbyGame(id: id, kickoff: kickoff, status: RugbyGameStatus(short: status, long: status), league: league,
                      home: team(home), away: team(away), homeScore: score?.0, awayScore: score?.1, week: nil)
        }
        cache.rugbyGames = [
            game(9001, at(-14, 21, 5), top14, 107, 100, "FT", (27, 20)),
            game(9002, at(-13, 16, 30), top14, 120, 96, "FT", (13, 34)),
            game(9003, at(-7, 14), championsCup, 96, 103, "FT", (31, 24)),
            game(9004, at(-6, 18, 30), championsCup, 107, 104, "FT", (22, 22)),
            game(9005, now.addingTimeInterval(-52 * 60), top14, 107, 99, "2H", (17, 10)),
            game(9006, at(1, 21, 5), top14, 96, 106, "NS", nil),
            game(9007, at(6, 16, 30), championsCup, 102, 107, "NS", nil),
            game(9008, at(7, 14), championsCup, 96, 95, "NS", nil),
        ]
        cache.teamsFetchedAt = Dictionary(uniqueKeysWithValues: RugbyFollow.teamIds.map { (String($0), now) })

        let table: [(Int, Int, Int, Int, Int, Int, Int)] = [
            // équipe, joués, gagnés, nuls, perdus, pour, contre
            (107, 11, 9, 0, 2, 362, 198), (96, 11, 8, 1, 2, 341, 215), (100, 11, 7, 0, 4, 287, 240),
            (103, 11, 7, 0, 4, 270, 251), (104, 11, 6, 1, 4, 266, 244), (95, 11, 6, 0, 5, 241, 255),
            (99, 11, 5, 1, 5, 258, 262), (106, 11, 5, 0, 6, 230, 259), (98, 11, 5, 0, 6, 222, 248),
            (105, 11, 4, 1, 6, 235, 270), (102, 11, 4, 0, 7, 214, 266), (101, 11, 4, 0, 7, 219, 281),
            (120, 11, 3, 0, 8, 190, 300), (123, 11, 2, 0, 9, 181, 327),
        ]
        cache.table = RugbyTable(leagueId: RugbyFollow.top14, season: season, rows: table.enumerated().map { index, row in
            RugbyStandingRow(position: index + 1, team: team(row.0), played: row.1, won: row.2, drawn: row.3, lost: row.4,
                             pointsFor: row.5, pointsAgainst: row.6, points: row.2 * 4 + row.3 * 2 + (row.0 == 107 ? 6 : 3),
                             form: nil)
        })
        cache.tableFetchedAt = now
        return cache
    }
}
