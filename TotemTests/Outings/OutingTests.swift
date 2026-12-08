import Foundation
import Testing
@testable import Totem

private final class FixtureToken {}

/// Vraie réponse de l'API (8 décembre 2026) : événements de Toulouse du week-end du 11 au 13 décembre,
/// requête de `OutingAPI` limitée à 60 lignes. Tableau JSON nu, comme le renvoie `/exports/json`.
enum OutingFixtures {
    static func weekend() throws -> Data {
        let url = try #require(Bundle(for: FixtureToken.self).url(forResource: "openagenda-toulouse-weekend", withExtension: "json"))
        return try Data(contentsOf: url)
    }
}

struct OutingWindowTests {
    private let time = TimeContext.paris

    @Test func weekdaysPointToTheComingWeekend() {
        let window = OutingRules.window(now: iso("2026-12-09T10:00:00+01:00"), time: time)
        #expect(window.start == iso("2026-12-11T18:00:00+01:00"))
        #expect(window.end == iso("2026-12-14T00:00:00+01:00"))
        #expect(window.key == "2026-12-11")
        #expect(OutingRules.window(now: iso("2026-12-07T00:00:00+01:00"), time: time).key == "2026-12-11")
    }

    @Test func weekendItselfKeepsItsWindowUntilSundayMidnight() {
        #expect(OutingRules.window(now: iso("2026-12-13T23:59:00+01:00"), time: time).key == "2026-12-11")
        #expect(OutingRules.window(now: iso("2026-12-14T00:00:00+01:00"), time: time).key == "2026-12-18")
    }

    @Test func springForwardWeekendIsAnHourShorter() {
        let window = OutingRules.window(now: iso("2027-03-24T12:00:00+01:00"), time: time)
        #expect(window.start == iso("2027-03-26T18:00:00+01:00"))
        #expect(window.end == iso("2027-03-29T00:00:00+02:00"))
        #expect(window.end.timeIntervalSince(window.start) == 53 * 3600)
    }

    @Test func homeCardOnlyOnFridayAndSaturday() {
        #expect(!OutingRules.showsHomeCard(now: iso("2026-12-10T12:00:00+01:00"), time: time))
        #expect(OutingRules.showsHomeCard(now: iso("2026-12-11T08:00:00+01:00"), time: time))
        #expect(OutingRules.showsHomeCard(now: iso("2026-12-12T22:00:00+01:00"), time: time))
        #expect(!OutingRules.showsHomeCard(now: iso("2026-12-13T12:00:00+01:00"), time: time))
    }

    @Test func oneSuccessfulReadPerDayAtMost() {
        let now = iso("2026-12-09T10:00:00+01:00")
        let window = OutingRules.window(now: now, time: time)
        var cache = OutingCache()
        #expect(OutingRules.shouldFetch(cache: cache, window: window, now: now, time: time))
        cache.windowKey = window.key
        cache.fetchedAt = now
        cache.lastAttempt = now
        #expect(!OutingRules.shouldFetch(cache: cache, window: window, now: now.addingTimeInterval(4 * 3600), time: time))
        #expect(OutingRules.shouldFetch(cache: cache, window: window, now: iso("2026-12-10T07:00:00+01:00"), time: time))
        // Échec récent : pas de nouvel essai avant trois heures.
        var failed = OutingCache()
        failed.lastAttempt = now
        #expect(!OutingRules.shouldFetch(cache: failed, window: window, now: now.addingTimeInterval(3600), time: time))
        #expect(OutingRules.shouldFetch(cache: failed, window: window, now: now.addingTimeInterval(3 * 3600), time: time))
    }

    @Test func readsOnlyWhenThePageIsWatched() {
        #expect(OutingRules.isWatched(page: .life, target: .life, hasScreen: false, isBlackout: false, isGoodNight: false, isAbsent: false))
        #expect(!OutingRules.isWatched(page: .home, target: .life, hasScreen: false, isBlackout: false, isGoodNight: false, isAbsent: false))
        #expect(!OutingRules.isWatched(page: .life, target: .life, hasScreen: true, isBlackout: false, isGoodNight: false, isAbsent: false))
        #expect(!OutingRules.isWatched(page: .life, target: .life, hasScreen: false, isBlackout: false, isGoodNight: true, isAbsent: false))
        #expect(!OutingRules.isWatched(page: .life, target: .life, hasScreen: false, isBlackout: false, isGoodNight: false, isAbsent: true))
    }

    @Test func requestTargetsToulouseAndTheWindow() throws {
        let window = OutingRules.window(now: iso("2026-12-09T10:00:00+01:00"), time: time)
        let url = try #require(OutingAPI.request(window: window).url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let filter = try #require(items.first { $0.name == "where" }?.value)
        #expect(filter.contains("location_city=\"Toulouse\""))
        #expect(filter.contains("lastdate_end >= \"2026-12-11T17:00:00Z\""))
        #expect(filter.contains("firstdate_begin <= \"2026-12-13T23:00:00Z\""))
        #expect(items.first { $0.name == "limit" }?.value == "400")
        #expect(url.host == "public.opendatasoft.com")
        // `/records` plafonne à 100 lignes : les grandes salles d'un week-end chargé passaient à la trappe.
        #expect(url.path.hasSuffix("/exports/json"))
    }
}

struct OutingParsingTests {
    private let time = TimeContext.paris

    @Test func realResponseIsParsed() throws {
        let events = try OutingRules.parse(OutingFixtures.weekend())
        #expect(events.count == 60)
        let carol = try #require(events.first { $0.id == "53835532" })
        #expect(carol.title == "Concert de Noël")
        #expect(carol.place != nil)
        #expect(carol.conditions?.hasPrefix("Entrée gratuite") == true)
        #expect(carol.sessions.count == 1)
        #expect(carol.statusId == 1)
        #expect(!carol.isOnline)
        let monument = try #require(events.first { $0.id == "91396718" })
        #expect(monument.sessions.count == 8)
        #expect(monument.sessions.contains { $0.start == iso("2026-12-13T14:30:00+01:00") })
        let concert = try #require(events.first { $0.id == "12490229" })
        #expect(concert.keywords.contains("concert"))
        #expect(concert.url?.host == "openagenda.com")
    }

    @Test func brokenRecordsAreSkippedNotTheWholeResponse() throws {
        let json = """
        {"total_count": 3, "results": [
          {"uid": "1", "title_fr": "Bon", "timings": "[{\\"begin\\": \\"2026-12-12T20:00:00+01:00\\", \\"end\\": \\"2026-12-12T22:00:00+01:00\\"}]",
           "status": {"id": 6}, "attendancemode": 2, "keywords_fr": "jazz"},
          {"uid": "2"},
          {"uid": 3, "title_fr": "Sans séances", "firstdate_begin": "2026-12-12T09:00:00+00:00",
           "lastdate_end": "2026-12-12T11:00:00+00:00", "timings": "pas du JSON"}
        ]}
        """
        let events = try OutingRules.parse(Data(json.utf8))
        #expect(events.map(\.id) == ["1", "3"])
        #expect(events[0].statusId == 6)
        #expect(events[0].isOnline)
        #expect(events[0].keywords == ["jazz"])
        #expect(events[1].sessions == [OutingSession(start: iso("2026-12-12T09:00:00Z"), end: iso("2026-12-12T11:00:00Z"))])
    }

    @Test func bothExportAndRecordsShapesAreRead() throws {
        let record = #"{"uid": "7", "title_fr": "Bal", "firstdate_begin": "2026-12-12T19:00:00+00:00", "lastdate_end": "2026-12-12T22:00:00+00:00"}"#
        #expect(try OutingRules.parse(Data("[\(record)]".utf8)).map(\.id) == ["7"])
        #expect(try OutingRules.parse(Data(#"{"total_count": 1, "results": [\#(record)]}"#.utf8)).map(\.id) == ["7"])
        #expect(throws: (any Error).self) { try OutingRules.parse(Data(#"{"error": "quota"}"#.utf8)) }
    }

    @Test func cacheKeepsOnlyWeekendSessions() throws {
        let window = OutingRules.window(now: iso("2026-12-09T10:00:00+01:00"), time: time)
        let trimmed = OutingRules.trimmed(try OutingRules.parse(OutingFixtures.weekend()), to: window)
        // Deux séances le 21 novembre et le 19 décembre : rien le week-end.
        #expect(!trimmed.contains { $0.id == "15503897" })
        let expo = try #require(trimmed.first { $0.id == "75936936" })
        #expect(expo.sessionCount == 122)
        #expect(expo.sessions.count <= 3)
        #expect(OutingRules.isOngoing(expo))
    }
}

struct OutingSelectionTests {
    private let time = TimeContext.paris
    private let now = iso("2026-12-09T10:00:00+01:00")

    private func picks(_ filter: OutingFilter = .all, limit: Int = 6, at date: Date? = nil) throws -> [OutingPick] {
        let window = OutingRules.window(now: now, time: time)
        return OutingRules.picks(try OutingRules.parse(OutingFixtures.weekend()), window: window, now: date ?? now,
                                 filter: filter, limit: limit, time: time)
    }

    @Test func selectionIsVariedAndLedByEveningsAndShows() throws {
        let chosen = try picks()
        #expect(chosen.count == 6)
        let categories = Dictionary(grouping: chosen, by: \.category)
        #expect(categories.values.allSatisfy { $0.count <= 2 })
        #expect(chosen.first?.category == .concert)
        #expect(chosen.contains { $0.isFree == true })
        let scores = chosen.map(\.score)
        #expect(scores == scores.sorted(by: >))
    }

    @Test func libraryServicesAndDuplicatesAreLeftOut() throws {
        let all = try picks(limit: 100)
        #expect(!all.contains { OutingRules.fold($0.event.title).contains("master-class") })
        #expect(!all.contains { OutingRules.fold($0.event.title).contains("club manga") })
        let forest = all.filter { OutingRules.fold($0.event.title).hasPrefix("bialowieza") }
        #expect(forest.count <= 1)
        #expect(!all.contains { $0.id == "15503897" })
    }

    @Test func freeFilterOnlyKeepsFreeEvents() throws {
        let free = try picks(.free, limit: 100)
        #expect(!free.isEmpty)
        #expect(free.allSatisfy { $0.isFree == true })
        #expect(free.contains { $0.id == "53835532" })
        // « Entrée à prix libre » n'est pas gratuit.
        #expect(!free.contains { $0.id == "12490229" })
    }

    @Test func categoryFiltersMatch() throws {
        #expect(try picks(.music, limit: 100).allSatisfy { $0.category == .concert })
        #expect(try picks(.exhibitions, limit: 100).allSatisfy { [.exhibition, .visit].contains($0.category) })
        #expect(try picks(.music, limit: 100).contains { $0.id == "17120831" })
    }

    @Test func sessionsAlreadyOverAreDropped() throws {
        let saturdayAfternoon = iso("2026-12-12T15:00:00+01:00")
        let chosen = try picks(limit: 100, at: saturdayAfternoon)
        #expect(chosen.allSatisfy { $0.sessions.allSatisfy { $0.end > saturdayAfternoon } })
        // Vendredi soir à la Chapelle des Carmélites : passé le samedi.
        #expect(!chosen.contains { $0.id == "68249282" })
    }

    @Test func cancelledAndOnlineEventsAreLeftOut() {
        let window = OutingRules.window(now: now, time: time)
        let session = OutingSession(start: iso("2026-12-12T20:00:00+01:00"), end: iso("2026-12-12T22:00:00+01:00"))
        let events = [
            OutingEvent(id: "a", title: "Concert annulé", keywords: ["concert"], sessions: [session], statusId: 6),
            OutingEvent(id: "b", title: "Concert en ligne", keywords: ["concert"], sessions: [session], isOnline: true),
            OutingEvent(id: "c", title: "Concert reprogrammé", keywords: ["concert"], sessions: [session], statusId: 2),
        ]
        #expect(OutingRules.picks(events, window: window, now: now, time: time).map(\.id) == ["c"])
    }

    @Test func categoriesAndPrices() throws {
        func event(_ title: String, keywords: [String] = [], conditions: String? = nil) -> OutingEvent {
            OutingEvent(id: title, title: title, conditions: conditions, keywords: keywords)
        }
        #expect(OutingRules.category(event("Psykup", keywords: ["metal"])) == .concert)
        #expect(OutingRules.category(event("LEAVING AMERICA", keywords: ["Documentaire"])) == .cinema)
        #expect(OutingRules.category(event("Fables ! par la compagnie Bajo El Mar")) == .show)
        #expect(OutingRules.category(event("Visite guidée de l'exposition \"Les vies de la photo\"")) == .visit)
        #expect(OutingRules.category(event("La Part des anges", keywords: ["exposition"])) == .exhibition)
        #expect(OutingRules.category(event("Lectures pour les 4 ans et +")) == .family)

        func price(_ conditions: String?) -> String? {
            let item = event("x", conditions: conditions)
            return OutingFormat.price(OutingPick(event: item, category: .other, isFree: OutingRules.isFree(item),
                                                 sessions: [], isOngoing: false, score: 0))
        }
        #expect(price("Entrée libre") == "Gratuit")
        #expect(price("Gratuit. Réservation en ligne") == "Gratuit")
        #expect(price("Entrée à prix libre / Sur place") == "Prix libre")
        #expect(price("12€") == "12\u{00A0}€")
        #expect(price("De 22.61 € à 32.88 €") == "Dès 22,61\u{00A0}€")
        #expect(price("À partir de 25.5 €") == "Dès 25,50\u{00A0}€")
        #expect(price("Plein tarif 9€, réduit 5€ | Gratuit : - 18 ans") == "Dès 5\u{00A0}€")
        #expect(price(nil) == nil)
        #expect(price("Sur inscription") == nil)
    }

    @Test func whenLabels() {
        let friday = OutingSession(start: iso("2026-12-11T20:00:00+01:00"), end: iso("2026-12-11T22:00:00+01:00"))
        let event = OutingEvent(id: "x", title: "x", sessions: [friday])
        let pick = OutingPick(event: event, category: .concert, isFree: nil, sessions: [friday], isOngoing: false, score: 0)
        #expect(OutingFormat.when(pick, now: iso("2026-12-09T10:00:00+01:00"), time: time) == "Ven. 20:00")
        #expect(OutingFormat.when(pick, now: iso("2026-12-10T10:00:00+01:00"), time: time) == "Demain 20:00")
        #expect(OutingFormat.when(pick, now: iso("2026-12-11T10:00:00+01:00"), time: time) == "Ce soir 20:00")
        let days = [12, 13].map { day in
            OutingSession(start: iso("2026-12-\(day)T10:00:00+01:00"), end: iso("2026-12-\(day)T18:00:00+01:00"))
        }
        let expo = OutingPick(event: OutingEvent(id: "e", title: "e", sessions: days), category: .exhibition, isFree: true,
                              sessions: days, isOngoing: true, score: 0)
        #expect(OutingFormat.when(expo, now: iso("2026-12-09T10:00:00+01:00"), time: time) == "Tout le week-end")
        let sunday = OutingPick(event: expo.event, category: .exhibition, isFree: true, sessions: [days[1]], isOngoing: true, score: 0)
        #expect(OutingFormat.when(sunday, now: iso("2026-12-09T10:00:00+01:00"), time: time) == "Dimanche")
        #expect(OutingFormat.window(OutingRules.window(now: iso("2026-12-09T10:00:00+01:00"), time: time), time: time)
                == "Du vendredi 11 au dimanche 13 décembre")
    }
}

@MainActor
struct LiveOutingsServiceTests {
    private let time = TimeContext.paris

    @Test func readsOncePerDayAndServesTheCacheAfterARestart() async throws {
        let transport = DataTransport(try OutingFixtures.weekend())
        let clock = TestClock(iso("2026-12-09T10:00:00+01:00"))
        let store = InMemoryLocalStore()
        let service = LiveOutingsService(transport: transport, clock: clock, time: time, store: store)
        #expect(service.status == .idle)
        await service.refreshIfNeeded()
        #expect(transport.callCount == 1)
        #expect(service.status == .loaded)
        #expect(service.window?.key == "2026-12-11")
        #expect(!service.events.isEmpty)

        clock.advance(by: 5 * 3600)
        await service.refreshIfNeeded()
        #expect(transport.callCount == 1)

        let restarted = LiveOutingsService(transport: transport, clock: clock, time: time, store: store)
        #expect(restarted.status == .loaded)
        #expect(restarted.events == service.events)
        await restarted.refreshIfNeeded()
        #expect(transport.callCount == 1)

        clock.set(iso("2026-12-10T09:00:00+01:00"))
        await restarted.refreshIfNeeded()
        #expect(transport.callCount == 2)
        #expect(restarted.updatedAt == iso("2026-12-10T09:00:00+01:00"))
        #expect(OutingFormat.attribution(updatedAt: restarted.updatedAt, time: time)
                == "Source : OpenAgenda, Licence Ouverte, mise à jour le 10 décembre à 9:00")
        #expect(OutingFormat.attribution(updatedAt: nil, time: time) == "Source : OpenAgenda, Licence Ouverte")
    }

    @Test func newWeekendDropsTheOldOne() async throws {
        let transport = DataTransport(try OutingFixtures.weekend())
        let clock = TestClock(iso("2026-12-12T10:00:00+01:00"))
        let service = LiveOutingsService(transport: transport, clock: clock, time: time, store: InMemoryLocalStore())
        await service.refreshIfNeeded()
        #expect(service.window?.key == "2026-12-11")
        clock.set(iso("2026-12-14T09:00:00+01:00"))
        await service.refreshIfNeeded()
        let window = try #require(service.window)
        #expect(window.key == "2026-12-18")
        // La réponse rejouée garde les seules séances du nouveau week-end : le concert du 13 est parti.
        #expect(!service.events.contains { $0.id == "53835532" })
        #expect(service.events.allSatisfy { $0.sessions.allSatisfy { $0.start < window.end && $0.end > window.start } })
    }

    @Test func demoFollowsTheComingWeekend() async {
        let clock = TestClock(iso("2026-12-09T10:00:00+01:00"))
        let demo = DemoOutingsService(clock: clock, time: time)
        let window = OutingRules.window(now: clock.now, time: time)
        let chosen = OutingRules.picks(demo.events, window: window, now: clock.now, time: time)
        #expect(chosen.count == 6)
        clock.set(iso("2026-12-15T10:00:00+01:00"))
        await demo.refreshIfNeeded()
        #expect(demo.window?.key == "2026-12-18")
    }
}
