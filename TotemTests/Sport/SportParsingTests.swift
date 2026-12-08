import Foundation
import Testing
@testable import Totem

struct JolpicaParsingTests {
    private let paris = TimeContext.paris

    @Test func calendarKeepsEverySessionSorted() throws {
        let calendar = try JolpicaParser.calendar(Data(SportFixtures.jolpicaCalendar.utf8))
        #expect(calendar.season == 2026)
        #expect(calendar.races.map(\.round) == [1, 2, 3, 18, 23])
        let australia = calendar.races[0]
        #expect(australia.frenchName == "Grand Prix d'Australie")
        #expect(australia.locality == "Melbourne")
        #expect(australia.sessions.map(\.kind) == [.firstPractice, .secondPractice, .thirdPractice, .qualifying, .race])
        #expect(australia.raceStart == iso("2026-03-08T04:00:00Z"))
        #expect(!australia.isSprintWeekend)
    }

    @Test func sprintWeekendOrdersSprintSessionsByTime() throws {
        let calendar = try JolpicaParser.calendar(Data(SportFixtures.jolpicaCalendar.utf8))
        let china = calendar.races[1]
        #expect(china.isSprintWeekend)
        #expect(china.sessions.map(\.kind) == [.firstPractice, .sprintQualifying, .sprint, .qualifying, .race])
        #expect(china.frenchName == "Grand Prix de Chine")
    }

    @Test func utcTimesBecomeParisTimesAcrossSpringChange() throws {
        // Passage à l'heure d'été le 29 mars 2026 à 1 h UTC : qualifications à UTC+1, course à UTC+2.
        let calendar = try JolpicaParser.calendar(Data(SportFixtures.jolpicaCalendar.utf8))
        let japan = try #require(calendar.races.first { $0.round == 3 })
        let format = FrenchFormat(time: paris)
        #expect(format.clock(try #require(japan.qualifying).start) == "7:00")
        #expect(format.clock(japan.raceStart) == "7:00")
        #expect(format.longDate(japan.raceStart) == "Dimanche 29 mars")
        #expect(format.clock(japan.sessions[0].start) == "3:30")
    }

    @Test func utcTimesBecomeParisTimesAcrossAutumnChange() throws {
        // Retour à l'heure d'hiver le 25 octobre 2026 : qualifications à UTC+2, course à UTC+1.
        let calendar = try JolpicaParser.calendar(Data(SportFixtures.jolpicaCalendar.utf8))
        let austin = try #require(calendar.races.first { $0.round == 18 })
        let format = FrenchFormat(time: paris)
        let qualifying = try #require(austin.qualifying)
        #expect(format.clock(qualifying.start) == "23:00")
        #expect(format.longDate(qualifying.start) == "Samedi 24 octobre")
        #expect(format.clock(austin.raceStart) == "21:00")
        #expect(format.longDate(austin.raceStart) == "Dimanche 25 octobre")
    }

    @Test func sessionWithoutTimeFallsBackToTheDay() throws {
        let parsed = try #require(JolpicaParser.instant(date: "1999-03-07", time: nil))
        #expect(parsed.0 == iso("1999-03-07T00:00:00Z"))
        #expect(parsed.1 == false)
        let zoneless = try #require(JolpicaParser.instant(date: "2026-03-08", time: "04:00:00"))
        #expect(zoneless.0 == iso("2026-03-08T04:00:00Z"))
    }

    @Test func standingsParseNumbersGivenAsText() throws {
        let drivers = try #require(try JolpicaParser.driverStandings(Data(SportFixtures.jolpicaDrivers.utf8)))
        #expect(drivers.season == 2026)
        #expect(drivers.round == 23)
        #expect(drivers.entries.map(\.driver.familyName) == ["Antonelli", "Verstappen", "Russell"])
        #expect(drivers.entries[0].points == 442)
        #expect(drivers.entries[0].wins == 10)
        #expect(drivers.entries[0].team == "Mercedes")
        #expect(drivers.entries[0].driver.code == "ANT")

        let constructors = try #require(try JolpicaParser.constructorStandings(Data(SportFixtures.jolpicaConstructors.utf8)))
        #expect(constructors.entries.map(\.name) == ["Mercedes", "Ferrari", "Red Bull"])
        #expect(constructors.entries[2].points == 485)
    }

    @Test func raceResultKeepsRetirements() throws {
        let result = try #require(try JolpicaParser.raceResult(Data(SportFixtures.jolpicaResults.utf8)))
        #expect(result.round == 23)
        #expect(F1Names.grandPrix(result.raceName) == "Grand Prix d'Abu Dhabi")
        #expect(result.entries.map(\.driver.familyName) == ["Verstappen", "Piastri", "Antonelli", "Gasly"])
        #expect(result.entries[0].time == "1:27:36.635")
        #expect(result.entries[1].time == "+1.672")
        #expect(result.entries[3].positionText == "R")
        #expect(result.entries[3].time == nil)
        #expect(result.entries[3].status == "Retired")
        #expect(F1Names.team(result.entries[3].team) == "Alpine")
    }

    @Test func qualifyingKeepsTheBestReachedPart() throws {
        let qualifying = try #require(try JolpicaParser.qualifying(Data(SportFixtures.jolpicaQualifying.utf8)))
        #expect(qualifying.entries[0].best == "1:23.956")
        #expect(qualifying.entries[2].best == "1:26.512")
        #expect(qualifying.entries[2].position == 22)
    }

    @Test func unpublishedRaceGivesNothing() throws {
        let data = Data(SportFixtures.jolpicaEmptyRace.utf8)
        #expect(try JolpicaParser.raceResult(data) == nil)
        #expect(try JolpicaParser.qualifying(data) == nil)
        #expect(try JolpicaParser.calendar(data).races.isEmpty)
        #expect(throws: JolpicaError.unreadable) { try JolpicaParser.calendar(Data("<html>".utf8)) }
    }

    @Test func resultColumnOnTheRealAustralianGrandPrix() throws {
        let result = try #require(try JolpicaParser.raceResult(Data(SportFixtures.jolpicaResultsAustralia2026.utf8)))
        #expect(result.leaderLaps == 58)
        #expect(result.entries.map(\.laps) == [58, 58, 57, 56, 55, 43, 21, 0])
        let texts = result.entries.map { F1ResultText.value($0, leaderLaps: result.leaderLaps) }
        #expect(texts == ["1:23:06.801", "+2.974", "À un tour", "À 2 tours", "À 3 tours", "Abandon", "Abandon", "Non partant"])
    }

    @Test func resultColumnForOtherStatuses() {
        func entry(_ positionText: String, _ status: String, time: String? = nil, laps: Int? = nil) -> F1ResultEntry {
            F1ResultEntry(position: 5, positionText: positionText, driver: F1Driver(givenName: "A", familyName: "B"),
                          team: "", points: 0, status: status, time: time, laps: laps)
        }
        #expect(F1ResultText.value(entry("12", "+1 Lap"), leaderLaps: nil) == "À un tour")
        #expect(F1ResultText.value(entry("15", "+3 Laps"), leaderLaps: nil) == "À 3 tours")
        #expect(F1ResultText.value(entry("D", "Disqualified"), leaderLaps: 58) == "Disqualifié")
        #expect(F1ResultText.value(entry("19", "Disqualified"), leaderLaps: 58) == "Disqualifié")
        #expect(F1ResultText.value(entry("20", "Did not start"), leaderLaps: 58) == "Non partant")
        #expect(F1ResultText.value(entry("W", "Withdrew"), leaderLaps: 58) == "Non partant")
        #expect(F1ResultText.value(entry("14", "Lapped", time: "+8.487"), leaderLaps: nil) == "Doublé")
        #expect(F1ResultText.value(entry("N", "Engine"), leaderLaps: 58) == "Engine")
        #expect(F1ResultText.value(entry("16", "+1 Lapse"), leaderLaps: 58) == "+1 Lapse")
    }

    @Test func unknownGrandPrixKeepsItsName() {
        #expect(F1Names.grandPrix("70th Anniversary Grand Prix") == "70th Anniversary Grand Prix")
        #expect(F1Names.grandPrix("Bahrain Grand Prix in Malaysia") == "Bahrain Grand Prix in Malaysia")
        #expect(F1Names.grandPrix("Mexico City Grand Prix") == "Grand Prix de Mexico")
    }
}

struct ApiSportsParsingTests {
    @Test func gamesUseTheUnixTimestamp() throws {
        let games = try ApiSportsParser.games(Data(SportFixtures.apiSportsGames.utf8))
        #expect(games.count == 2)
        let vannes = try #require(games.first { $0.id == 45923 })
        #expect(vannes.kickoff == iso("2024-09-08T21:05:00+02:00"))
        #expect(vannes.status.phase == .finished)
        #expect(vannes.status.label == "Terminé")
        #expect(vannes.home.displayName == "RC Vannes")
        #expect(vannes.away.shortName == "Toulouse")
        #expect(vannes.homeScore == 18)
        #expect(vannes.awayScore == 43)
        #expect(vannes.league.displayName == "Top 14")
        #expect(vannes.involvesFollowedTeam)
        #expect(SportFormat(time: .paris).outcome(vannes) == .win)
    }

    @Test func standingsUseFrenchNamesOverTruncatedOnes() throws {
        let table = try #require(try ApiSportsParser.standings(Data(SportFixtures.apiSportsStandings.utf8), league: 16, season: 2024))
        #expect(table.season == 2024)
        #expect(table.rows.count == 2)
        let first = table.rows[0]
        #expect(first.team.name == "Lousa")
        #expect(first.team.shortName == "Toulouse")
        #expect(first.played == 26)
        #expect(first.won == 18)
        #expect(first.drawn == 1)
        #expect(first.lost == 7)
        #expect(first.difference == 429)
        #expect(first.points == 90)
        #expect(table.rows[1].team.shortName == "UBB")
    }

    @Test func statusGivesTheAccountUsage() throws {
        let account = try ApiSportsParser.account(Data(SportFixtures.apiSportsStatus.utf8))
        #expect(account == ApiSportsAccount(used: 1, dailyLimit: 100, plan: "Free", active: true))
    }

    @Test func missingKeyIsATokenProblemEvenWithAnInternalCode() {
        let problem = ApiSportsParser.problem(Data(SportFixtures.apiSportsMissingKey.utf8))
        guard case .token = problem else {
            Issue.record("Attendu : problème de clé, reçu \(String(describing: problem))")
            return
        }
        #expect(throws: ApiSportsDecodeError.self) { try ApiSportsParser.games(Data(SportFixtures.apiSportsMissingKey.utf8)) }
    }

    @Test func dailyLimitStopsTheDay() {
        let problem = ApiSportsParser.problem(Data(SportFixtures.apiSportsDailyLimit.utf8))
        #expect(problem == .dailyLimit)
        #expect(problem?.halts == true)
        #expect(ApiSportsParser.problem(Data(SportFixtures.apiSportsGames.utf8)) == nil)
    }

    @Test func statusCodesMapToPhases() {
        let phases = ["NS", "1H", "HT", "2H", "ET", "BT", "PT", "INTR", "FT", "AET", "AW", "POST", "CANC", "ABD", "XX"]
            .map { RugbyGameStatus(short: $0, long: "").phase }
        #expect(phases == [.scheduled, .live, .live, .live, .live, .live, .live, .live, .finished, .finished, .finished,
                           .postponed, .cancelled, .cancelled, .unknown])
        #expect(RugbyGameStatus(short: "HT", long: "Halftime").label == "Mi-temps")
    }

    @Test func seasonStartsInJuly() {
        #expect(RugbyFollow.season(for: iso("2026-12-08T12:00:00+01:00"), time: .paris) == 2026)
        #expect(RugbyFollow.season(for: iso("2027-05-20T12:00:00+02:00"), time: .paris) == 2026)
        #expect(RugbyFollow.season(for: iso("2027-07-01T00:30:00+02:00"), time: .paris) == 2027)
        #expect(RugbyFollow.season(for: iso("2027-06-30T23:30:00+02:00"), time: .paris) == 2026)
    }
}
