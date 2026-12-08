import Foundation
import Testing
@testable import Totem

enum SportTestData {
    static func calendar() -> F1Calendar {
        try! JolpicaParser.calendar(Data(SportFixtures.jolpicaCalendar.utf8))
    }

    static func game(id: Int = 1, kickoff: Date, status: String = "NS", home: Int = RugbyFollow.toulouse, away: Int = 103,
                     homeScore: Int? = nil, awayScore: Int? = nil, league: Int = RugbyFollow.top14) -> RugbyGame {
        RugbyGame(id: id, kickoff: kickoff, status: RugbyGameStatus(short: status, long: status),
                  league: RugbyLeagueRef(id: league, name: "Top 14", season: 2026),
                  home: RugbyTeamRef(id: home, name: "Home"), away: RugbyTeamRef(id: away, name: "Away"),
                  homeScore: homeScore, awayScore: awayScore)
    }
}

struct SportAgendaTests {
    private let kickoff = iso("2026-12-12T21:05:00+01:00")

    @Test func scheduledGameIsLiveDuringItsWindowOnly() {
        let game = SportTestData.game(kickoff: kickoff)
        #expect(!SportAgenda.isLive(game, now: kickoff.addingTimeInterval(-60)))
        #expect(SportAgenda.isLive(game, now: kickoff.addingTimeInterval(10 * 60)))
        #expect(!SportAgenda.isLive(game, now: kickoff.addingTimeInterval(SportFetchPolicy.liveWindow)))
    }

    @Test func liveStatusKeepsTheGameLiveUntilTheOverrunEnds() {
        let game = SportTestData.game(kickoff: kickoff, status: "2H")
        #expect(SportAgenda.isLive(game, now: kickoff.addingTimeInterval(3 * 3600)))
        #expect(!SportAgenda.isLive(game, now: kickoff.addingTimeInterval(SportFetchPolicy.overrunWindow)))
        let finished = SportTestData.game(kickoff: kickoff, status: "FT", homeScore: 24, awayScore: 17)
        #expect(!SportAgenda.isLive(finished, now: kickoff.addingTimeInterval(60 * 60)))
    }

    @Test func followedGamesHaveNoDuplicateAndNoOtherTeam() {
        let derby = SportTestData.game(id: 7, kickoff: kickoff, home: RugbyFollow.toulouse, away: RugbyFollow.bordeaux)
        let other = SportTestData.game(id: 8, kickoff: kickoff, home: 103, away: 104)
        let earlier = SportTestData.game(id: 9, kickoff: kickoff.addingTimeInterval(-86_400), home: RugbyFollow.bordeaux)
        #expect(SportAgenda.followedGames([derby, other, derby, earlier]).map(\.id) == [9, 7])
    }

    @Test func upcomingAndRecentGames() {
        let now = kickoff
        let played = SportTestData.game(id: 1, kickoff: now.addingTimeInterval(-7 * 86_400), status: "FT", homeScore: 30, awayScore: 12)
        let cancelled = SportTestData.game(id: 2, kickoff: now.addingTimeInterval(86_400), status: "CANC")
        let next = SportTestData.game(id: 3, kickoff: now.addingTimeInterval(7 * 86_400))
        let live = SportTestData.game(id: 4, kickoff: now.addingTimeInterval(-20 * 60))
        let games = [played, cancelled, next, live]
        #expect(SportAgenda.upcomingGames(games, now: now, limit: 5).map(\.id) == [4, 3])
        #expect(SportAgenda.recentResults(games, limit: 5).map(\.id) == [1])
    }

    @Test func nextRaceIsTheFirstNotFinished() {
        let calendar = SportTestData.calendar()
        #expect(SportAgenda.nextRace(calendar, now: iso("2026-03-08T05:00:00Z"))?.round == 1)
        #expect(SportAgenda.nextRace(calendar, now: iso("2026-03-08T06:30:00Z"))?.round == 2)
        #expect(SportAgenda.nextRace(calendar, now: iso("2026-12-08T12:00:00Z")) == nil)
    }

    @Test func liveRugbyComesBeforeAnOngoingSession() throws {
        let calendar = SportTestData.calendar()
        let now = iso("2026-03-08T04:30:00Z")
        let live = SportTestData.game(kickoff: now.addingTimeInterval(-15 * 60))
        #expect(SportAgenda.headline(now: now, calendar: calendar, games: [live]) == .rugbyLive(live))
        guard case .f1Live(let race, let session) = SportAgenda.headline(now: now, calendar: calendar, games: []) else {
            Issue.record("Course attendue en direct")
            return
        }
        #expect(race.round == 1)
        #expect(session.kind == .race)
    }

    @Test func upcomingHeadlineIsTheEarliestEvent() {
        let calendar = SportTestData.calendar()
        let now = iso("2026-03-10T12:00:00Z")
        let soon = SportTestData.game(kickoff: iso("2026-03-12T20:00:00Z"))
        let postponed = SportTestData.game(id: 2, kickoff: iso("2026-03-11T20:00:00Z"), status: "POST")
        #expect(SportAgenda.headline(now: now, calendar: calendar, games: [soon, postponed]) == .upcoming(.rugby(soon)))
        guard case .upcoming(.f1(let race, let session)) = SportAgenda.headline(now: now, calendar: calendar, games: []) else {
            Issue.record("Séance F1 attendue")
            return
        }
        #expect(race.round == 2)
        #expect(session.kind == .firstPractice)
    }

    @Test func homeCardOnlyForLiveGamesOrTodaysEvents() {
        let calendar = SportTestData.calendar()
        let quietDay = iso("2026-03-10T12:00:00+01:00")
        #expect(SportAgenda.homeContent(now: quietDay, calendar: calendar, games: [], time: .paris) == nil)

        let tonight = SportTestData.game(kickoff: iso("2026-03-10T21:05:00+01:00"))
        #expect(SportAgenda.homeContent(now: quietDay, calendar: calendar, games: [tonight], time: .paris) == .today([.rugby(tonight)]))

        let duringGame = tonight.kickoff.addingTimeInterval(30 * 60)
        #expect(SportAgenda.homeContent(now: duringGame, calendar: calendar, games: [tonight], time: .paris) == .live([tonight]))

        // Dimanche du Grand Prix d'Australie à Paris : la course de 5:00 est du jour.
        guard case .today(let events) = SportAgenda.homeContent(now: iso("2026-03-08T12:00:00+01:00"), calendar: calendar,
                                                                games: [], time: .paris) else {
            Issue.record("Course du jour attendue")
            return
        }
        #expect(events.map(\.id) == ["f1-2026-1-race"])
    }
}

struct SportFormatTests {
    private let format = SportFormat(time: .paris)
    private let now = iso("2026-12-08T12:00:00+01:00")

    @Test func countdownWords() {
        #expect(format.countdown(to: now.addingTimeInterval(3 * 86_400 + 4 * 3600), now: now) == "dans 3 j 4 h")
        #expect(format.countdown(to: now.addingTimeInterval(2 * 86_400), now: now) == "dans 2 j")
        #expect(format.countdown(to: now.addingTimeInterval(5 * 3600 + 12 * 60), now: now) == "dans 5 h 12")
        #expect(format.countdown(to: now.addingTimeInterval(5 * 3600 + 5 * 60), now: now) == "dans 5 h 05")
        #expect(format.countdown(to: now.addingTimeInterval(12 * 60 + 30), now: now) == "dans 12 min")
        #expect(format.countdown(to: now.addingTimeInterval(30), now: now) == "imminent")
        #expect(format.countdown(to: now.addingTimeInterval(-60), now: now) == "imminent")
    }

    @Test func scoreAndWhen() {
        let game = SportTestData.game(kickoff: iso("2026-12-08T21:05:00+01:00"), status: "FT", homeScore: 24, awayScore: 17)
        #expect(format.score(game) == "24 – 17")
        #expect(format.score(SportTestData.game(kickoff: now)) == "–")
        #expect(format.when(game.kickoff, now: now) == "Aujourd'hui · 21:05")
        #expect(format.points(25) == "25")
    }

    @Test func outcomeFromTheFollowedTeamSide() {
        let kickoff = iso("2026-12-06T16:30:00+01:00")
        let awayWin = SportTestData.game(kickoff: kickoff, status: "FT", home: 103, away: RugbyFollow.bordeaux, homeScore: 20, awayScore: 27)
        #expect(format.outcome(awayWin) == .win)
        let homeLoss = SportTestData.game(kickoff: kickoff, status: "FT", homeScore: 10, awayScore: 13)
        #expect(format.outcome(homeLoss) == .loss)
        let draw = SportTestData.game(kickoff: kickoff, status: "FT", homeScore: 13, awayScore: 13)
        #expect(format.outcome(draw)?.letter == "N")
        let derby = SportTestData.game(kickoff: kickoff, status: "FT", home: RugbyFollow.toulouse, away: RugbyFollow.bordeaux,
                                       homeScore: 30, awayScore: 20)
        #expect(format.outcome(derby) == nil)
        #expect(format.outcome(SportTestData.game(kickoff: kickoff, status: "2H", homeScore: 3, awayScore: 0)) == nil)
    }
}

struct SportF1PlannerTests {
    private func cache(fetched: Date) -> SportCache {
        var cache = SportCache()
        cache.calendar = SportTestData.calendar()
        cache.calendarFetchedAt = fetched
        return cache
    }

    @Test func nothingWhenNobodyLooks() {
        #expect(SportFetchPlanner.f1Requests(now: iso("2026-03-08T07:00:00Z"), cache: SportCache(), attention: .none).isEmpty)
    }

    @Test func homeOnlyNeedsTheDailyCalendar() {
        let now = iso("2026-03-08T07:00:00Z")
        #expect(SportFetchPlanner.f1Requests(now: now, cache: SportCache(), attention: .home) == [.f1Calendar(season: "current")])
        #expect(SportFetchPlanner.f1Requests(now: now, cache: cache(fetched: now.addingTimeInterval(-3600)), attention: .home).isEmpty)
        #expect(SportFetchPlanner.f1Requests(now: now, cache: cache(fetched: now.addingTimeInterval(-86_400)), attention: .home)
            == [.f1Calendar(season: "current")])
    }

    @Test func failedCalendarWaitsTwoHours() {
        let now = iso("2026-03-08T07:00:00Z")
        var cache = SportCache()
        cache.attempts[SportRequest.f1Calendar(season: "current").key] = now.addingTimeInterval(-3600)
        #expect(SportFetchPlanner.f1Requests(now: now, cache: cache, attention: .home).isEmpty)
        cache.attempts[SportRequest.f1Calendar(season: "current").key] = now.addingTimeInterval(-2 * 3600)
        #expect(SportFetchPlanner.f1Requests(now: now, cache: cache, attention: .home) == [.f1Calendar(season: "current")])
    }

    @Test func afterTheRaceTheSportPageAsksForResultsAndStandings() {
        let now = iso("2026-03-08T07:00:00Z")
        let requests = SportFetchPlanner.f1Requests(now: now, cache: cache(fetched: now.addingTimeInterval(-3600)), attention: .sportPage)
        #expect(requests == [.f1Drivers(season: 2026), .f1Constructors(season: 2026),
                             .f1Results(season: 2026, round: 1), .f1Qualifying(season: 2026, round: 1)])
    }

    @Test func resultsNotPublishedYetAreRetriedEveryThirtyMinutes() {
        let now = iso("2026-03-08T08:00:00Z")
        var cache = cache(fetched: now.addingTimeInterval(-3600))
        cache.drivers = F1DriverTable(season: 2026, round: 1, entries: [])
        cache.driversFetchedAt = now.addingTimeInterval(-600)
        cache.constructors = F1ConstructorTable(season: 2026, round: 1, entries: [])
        cache.constructorsFetchedAt = now.addingTimeInterval(-600)
        cache.qualifying = F1QualifyingResult(season: 2026, round: 1, raceName: "", entries: [])
        let results = SportRequest.f1Results(season: 2026, round: 1)
        cache.attempts[results.key] = now.addingTimeInterval(-10 * 60)
        #expect(SportFetchPlanner.f1Requests(now: now, cache: cache, attention: .sportPage).isEmpty)
        cache.attempts[results.key] = now.addingTimeInterval(-30 * 60)
        #expect(SportFetchPlanner.f1Requests(now: now, cache: cache, attention: .sportPage) == [results])
    }

    @Test func standingsBehindTheLastRaceAreChased() {
        let now = iso("2026-03-08T08:00:00Z")
        var cache = cache(fetched: now.addingTimeInterval(-3600))
        cache.drivers = F1DriverTable(season: 2025, round: 24, entries: [])
        cache.driversFetchedAt = now.addingTimeInterval(-600)
        cache.constructors = F1ConstructorTable(season: 2026, round: 1, entries: [])
        cache.constructorsFetchedAt = now.addingTimeInterval(-600)
        cache.raceResult = F1RaceResult(season: 2026, round: 1, raceName: "", entries: [])
        cache.qualifying = F1QualifyingResult(season: 2026, round: 1, raceName: "", entries: [])
        #expect(SportFetchPlanner.f1Requests(now: now, cache: cache, attention: .sportPage) == [.f1Drivers(season: 2026)])
    }

    @Test func seasonOverLooksForTheNextCalendarOncePerDay() {
        let now = iso("2026-12-08T12:00:00Z")
        var cache = cache(fetched: now.addingTimeInterval(-3600))
        #expect(SportFetchPlanner.f1Requests(now: now, cache: cache, attention: .home) == [.f1Calendar(season: "2027")])
        cache.nextSeasonCheckedAt = now.addingTimeInterval(-3600)
        #expect(SportFetchPlanner.f1Requests(now: now, cache: cache, attention: .home).isEmpty)
    }

    @Test func clockGoingBackDoesNotFreezeTheCache() {
        let now = iso("2026-03-08T07:00:00Z")
        #expect(SportFetchPlanner.isStale(now.addingTimeInterval(3600), now: now))
        #expect(!SportFetchPlanner.isStale(now.addingTimeInterval(-3600), now: now))
    }
}

struct SportRugbyPlannerTests {
    private let now = iso("2026-12-12T21:30:00+01:00")

    private func freshCache(_ games: [RugbyGame] = []) -> SportCache {
        var cache = SportCache()
        cache.rugbyGames = games
        for team in RugbyFollow.teamIds { cache.teamsFetchedAt[String(team)] = now.addingTimeInterval(-3600) }
        cache.tableFetchedAt = now.addingTimeInterval(-3600)
        return cache
    }

    private func ledger(used: Int) -> ApiSportsLedger {
        var ledger = ApiSportsLedger()
        ledger.day = ApiSportsBudget.utcDay(now)
        ledger.requests = used
        return ledger
    }

    @Test func routineCallsForBothTeamsAndTheTable() {
        let home = SportFetchPlanner.rugbyRequests(now: now, cache: SportCache(), ledger: ledger(used: 0), attention: .home, time: .paris)
        #expect(home == [.rugbyTeam(teamId: 107, season: 2026), .rugbyTeam(teamId: 96, season: 2026)])
        let page = SportFetchPlanner.rugbyRequests(now: now, cache: SportCache(), ledger: ledger(used: 0), attention: .sportPage, time: .paris)
        #expect(page.last == .rugbyTable(league: 16, season: 2026))
        #expect(SportFetchPlanner.rugbyRequests(now: now, cache: SportCache(), ledger: ledger(used: 0), attention: .none, time: .paris).isEmpty)
    }

    @Test func routineStopsAtItsCeiling() {
        let requests = SportFetchPlanner.rugbyRequests(now: now, cache: SportCache(), ledger: ledger(used: ApiSportsBudget.routineCeiling),
                                                       attention: .sportPage, time: .paris)
        #expect(requests.isEmpty)
    }

    @Test func liveGameIsPolledEveryFiveMinutes() {
        let game = SportTestData.game(id: 42, kickoff: now.addingTimeInterval(-25 * 60))
        var cache = freshCache([game])
        #expect(SportFetchPlanner.rugbyRequests(now: now, cache: cache, ledger: ledger(used: 2), attention: .home, time: .paris)
            == [.rugbyGame(id: 42)])
        cache.attempts[SportRequest.rugbyGame(id: 42).key] = now.addingTimeInterval(-4 * 60)
        #expect(SportFetchPlanner.rugbyRequests(now: now, cache: cache, ledger: ledger(used: 3), attention: .home, time: .paris).isEmpty)
        cache.attempts[SportRequest.rugbyGame(id: 42).key] = now.addingTimeInterval(-5 * 60)
        #expect(SportFetchPlanner.rugbyRequests(now: now, cache: cache, ledger: ledger(used: 3), attention: .home, time: .paris)
            == [.rugbyGame(id: 42)])
    }

    @Test func lowBudgetStretchesTheLiveInterval() {
        // 5 appels restants, 120 min de fenêtre : un appel toutes les 24 min.
        let game = SportTestData.game(id: 42, kickoff: now.addingTimeInterval(-30 * 60))
        var cache = freshCache([game])
        cache.attempts[SportRequest.rugbyGame(id: 42).key] = now.addingTimeInterval(-20 * 60)
        let low = ledger(used: ApiSportsBudget.usable - 5)
        #expect(SportFetchPlanner.rugbyRequests(now: now, cache: cache, ledger: low, attention: .home, time: .paris).isEmpty)
        cache.attempts[SportRequest.rugbyGame(id: 42).key] = now.addingTimeInterval(-24 * 60)
        #expect(SportFetchPlanner.rugbyRequests(now: now, cache: cache, ledger: low, attention: .home, time: .paris) == [.rugbyGame(id: 42)])
        #expect(SportFetchPlanner.rugbyRequests(now: now, cache: cache, ledger: ledger(used: ApiSportsBudget.usable),
                                                attention: .home, time: .paris).isEmpty)
    }

    @Test func overrunGameIsCheckedEveryHalfHour() {
        let game = SportTestData.game(id: 42, kickoff: now.addingTimeInterval(-3 * 3600), status: "2H")
        var cache = freshCache([game])
        cache.attempts[SportRequest.rugbyGame(id: 42).key] = now.addingTimeInterval(-20 * 60)
        #expect(SportFetchPlanner.rugbyRequests(now: now, cache: cache, ledger: ledger(used: 10), attention: .home, time: .paris).isEmpty)
        cache.attempts[SportRequest.rugbyGame(id: 42).key] = now.addingTimeInterval(-30 * 60)
        #expect(SportFetchPlanner.rugbyRequests(now: now, cache: cache, ledger: ledger(used: 10), attention: .home, time: .paris)
            == [.rugbyGame(id: 42)])
        let finished = SportTestData.game(id: 42, kickoff: now.addingTimeInterval(-3 * 3600), status: "FT", homeScore: 20, awayScore: 3)
        #expect(SportFetchPlanner.liveCandidates(now: now, games: [finished]).isEmpty)
    }

    @Test func haltedKeyStopsEverything() {
        let game = SportTestData.game(id: 42, kickoff: now.addingTimeInterval(-25 * 60))
        var halted = ledger(used: 1)
        halted.halted = "Clé refusée"
        #expect(SportFetchPlanner.rugbyRequests(now: now, cache: freshCache([game]), ledger: halted, attention: .sportPage, time: .paris).isEmpty)
    }

    @Test func tableIsReadAgainAfterAFollowedTop14Game() {
        let finished = SportTestData.game(kickoff: now.addingTimeInterval(-4 * 3600), status: "FT", homeScore: 30, awayScore: 10)
        var cache = freshCache([finished])
        cache.tableFetchedAt = now.addingTimeInterval(-5 * 3600)
        #expect(SportFetchPlanner.tableBehindMatch(now: now, cache: cache))
        #expect(SportFetchPlanner.rugbyRequests(now: now, cache: cache, ledger: ledger(used: 5), attention: .sportPage, time: .paris)
            == [.rugbyTable(league: 16, season: 2026)])
        cache.tableFetchedAt = now.addingTimeInterval(-3600)
        #expect(!SportFetchPlanner.tableBehindMatch(now: now, cache: cache))
        let cup = SportTestData.game(kickoff: now.addingTimeInterval(-4 * 3600), status: "FT", homeScore: 30, awayScore: 10, league: 54)
        cache.rugbyGames = [cup]
        cache.tableFetchedAt = now.addingTimeInterval(-5 * 3600)
        #expect(!SportFetchPlanner.tableBehindMatch(now: now, cache: cache))
    }
}

struct ApiSportsBudgetTests {
    @Test func liveIntervalStretchesToCoverTheWindow() {
        #expect(ApiSportsBudget.liveInterval(remaining: 85, liveGames: 1, windowLeft: 150 * 60) == TimeInterval(5 * 60))
        #expect(ApiSportsBudget.liveInterval(remaining: 5, liveGames: 1, windowLeft: 120 * 60) == TimeInterval(24 * 60))
        #expect(ApiSportsBudget.liveInterval(remaining: 10, liveGames: 2, windowLeft: 100 * 60) == TimeInterval(20 * 60))
        #expect(ApiSportsBudget.liveInterval(remaining: 0, liveGames: 1, windowLeft: 3600) == nil)
        #expect(ApiSportsBudget.liveInterval(remaining: 10, liveGames: 0, windowLeft: 3600) == nil)
    }

    @Test func ledgerResetsAtUtcMidnightNotParisMidnight() {
        var ledger = ApiSportsLedger()
        ledger.roll(now: iso("2026-12-08T22:00:00Z"), fingerprint: "a")
        ledger.requests = 40
        // 0:30 à Paris, encore le 8 en UTC.
        ledger.roll(now: iso("2026-12-09T00:30:00+01:00"), fingerprint: "a")
        #expect(ledger.requests == 40)
        ledger.roll(now: iso("2026-12-09T00:30:00Z"), fingerprint: "a")
        #expect(ledger.requests == 0)
    }

    @Test func clockGoingBackDoesNotGiveTheBudgetBack() {
        var ledger = ApiSportsLedger()
        ledger.roll(now: iso("2026-12-09T10:00:00Z"), fingerprint: "a")
        ledger.requests = 50
        ledger.roll(now: iso("2026-12-08T10:00:00Z"), fingerprint: "a")
        #expect(ledger.requests == 50)
    }

    @Test func newKeyLiftsTheHaltButKeepsTheCount() {
        var ledger = ApiSportsLedger()
        ledger.roll(now: iso("2026-12-08T10:00:00Z"), fingerprint: "a")
        ledger.requests = 3
        ledger.halted = "Clé refusée"
        ledger.roll(now: iso("2026-12-08T11:00:00Z"), fingerprint: "a")
        #expect(ledger.halted != nil)
        ledger.roll(now: iso("2026-12-08T11:00:00Z"), fingerprint: "b")
        #expect(ledger.halted == nil)
        #expect(ledger.requests == 3)
    }

    @Test func serverCountWinsWhenHigher() {
        var ledger = ApiSportsLedger()
        ledger.requests = 4
        ledger.noteServerRemaining(30)
        #expect(ledger.used == 70)
        #expect(ApiSportsBudget.remaining(ledger) == 15)
        #expect(!ApiSportsBudget.allowsRoutine(ledger))
        #expect(ApiSportsBudget.allowsLive(ledger))
        ledger.noteServerRemaining(90)
        #expect(ledger.used == 70)
    }
}

struct SportCacheTests {
    @Test func mergeReplacesKnownGamesAndForgetsOldOnes() {
        let now = iso("2026-12-08T12:00:00Z")
        var cache = SportCache()
        let old = SportTestData.game(id: 1, kickoff: now.addingTimeInterval(-61 * 86_400), status: "FT", homeScore: 1, awayScore: 0)
        let upcoming = SportTestData.game(id: 2, kickoff: now.addingTimeInterval(86_400))
        cache.rugbyGames = [old, upcoming]
        var started = upcoming
        started.status = RugbyGameStatus(short: "1H", long: "First Half")
        started.homeScore = 7
        started.awayScore = 0
        let other = SportTestData.game(id: 3, kickoff: now.addingTimeInterval(-86_400))
        cache.merge([started, other], now: now)
        #expect(cache.rugbyGames.map(\.id) == [3, 2])
        #expect(cache.rugbyGames.last?.homeScore == 7)
    }

    @Test func damagedCacheKeepsWhatItCanRead() throws {
        let json = #"{"calendarFetchedAt":"2026-12-08T10:00:00Z","rugbyGames":5,"attempts":{"f1.drivers":"2026-12-08T09:00:00Z"}}"#
        let cache = try JSONCoding.decoder.decode(SportCache.self, from: Data(json.utf8))
        #expect(cache.calendarFetchedAt == iso("2026-12-08T10:00:00Z"))
        #expect(cache.rugbyGames.isEmpty)
        #expect(cache.attempts["f1.drivers"] == iso("2026-12-08T09:00:00Z"))
    }

    @Test func attentionFollowsWhatTheScreenShows() {
        #expect(SportAttention.evaluate(page: .home, hasScreen: false, isBlackout: false, isGoodNight: false, isAbsent: false) == .home)
        #expect(SportAttention.evaluate(page: nil, hasScreen: false, isBlackout: false, isGoodNight: false, isAbsent: false) == .home)
        #expect(SportAttention.evaluate(page: .sport, hasScreen: false, isBlackout: false, isGoodNight: false, isAbsent: false) == .sportPage)
        #expect(SportAttention.evaluate(page: .weather, hasScreen: false, isBlackout: false, isGoodNight: false, isAbsent: false) == .none)
        #expect(SportAttention.evaluate(page: .sport, hasScreen: true, isBlackout: false, isGoodNight: false, isAbsent: false) == .none)
        #expect(SportAttention.evaluate(page: .sport, hasScreen: false, isBlackout: false, isGoodNight: false, isAbsent: true) == .none)
    }
}
