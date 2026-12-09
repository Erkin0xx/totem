import Foundation
import Testing
@testable import Totem

struct TransitRulesTests {
    let now = TisseoFixtures.now
    let format = FrenchFormat(time: .paris)
    let lineA = TisseoFixtures.lineA
    let lineT1 = TisseoFixtures.lineT1
    let lineB = TransitLine(id: "line:62", shortName: "B")
    let bus14 = TransitLine(id: "line:14", shortName: "14")

    private func at(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(seconds) }

    // MARK: Minutes restantes

    @Test func minutesRoundDownAndNeverNegative() {
        #expect(TransitRules.minutesUntil(at(0), now: now) == 0)
        #expect(TransitRules.minutesUntil(at(59), now: now) == 0)
        #expect(TransitRules.minutesUntil(at(60), now: now) == 1)
        #expect(TransitRules.minutesUntil(at(179), now: now) == 2)
        #expect(TransitRules.minutesUntil(at(-40), now: now) == 0)
    }

    @Test func countdownPartsSplitValueAndUnit() {
        let imminent = TransitRules.countdownParts(at(45), now: now, format: format)
        #expect(imminent.value == "Imminent" && imminent.unit == nil)
        let soon = TransitRules.countdownParts(at(3 * 60 + 50), now: now, format: format)
        #expect(soon.value == "3" && soon.unit == "min")
        let later = TransitRules.countdownParts(at(75 * 60), now: now, format: format)
        #expect(later.value == format.clock(at(75 * 60)) && later.unit == nil)
    }

    @Test func countdownPartsAtTheEdges() {
        let past = TransitRules.countdownParts(at(-20), now: now, format: format)
        #expect(past.value == TransitRules.imminentLabel && past.unit == nil)
        let oneMinute = TransitRules.countdownParts(at(60), now: now, format: format)
        #expect(oneMinute.value == "1" && oneMinute.unit == "min")
        let lastMinutes = TransitRules.countdownParts(at(59 * 60), now: now, format: format)
        #expect(lastMinutes.value == "59" && lastMinutes.unit == "min")
        let oneHour = TransitRules.countdownParts(at(60 * 60), now: now, format: format)
        #expect(oneHour.value == format.clock(at(60 * 60)) && oneHour.unit == nil)
    }

    @Test func countdownTexts() {
        #expect(TransitRules.countdown(at(-20), now: now, format: format) == "imminent")
        #expect(TransitRules.countdown(at(45), now: now, format: format) == "imminent")
        #expect(TransitRules.countdown(at(60), now: now, format: format) == "dans 1 min")
        #expect(TransitRules.countdown(at(3 * 60 + 50), now: now, format: format) == "dans 3 min")
        #expect(TransitRules.countdown(at(59 * 60), now: now, format: format) == "dans 59 min")
        #expect(TransitRules.countdown(at(65 * 60), now: now, format: format) == "à 9:05")
        #expect(TransitRules.shortCountdown(at(7 * 60), now: now, format: format) == "7 min")
        #expect(TransitRules.shortCountdown(at(90 * 60), now: now, format: format) == "9:30")
        #expect(TransitRules.shortCountdown(at(10), now: now, format: format) == "imminent")
    }

    @Test func countdownAcrossMidnight() {
        let late = iso("2026-12-08T23:58:00+01:00")
        let departure = TisseoParser.parseDate("2026-12-09 00:05", time: .paris)!
        #expect(departure == iso("2026-12-09T00:05:00+01:00"))
        #expect(TransitRules.countdown(departure, now: late, format: format) == "dans 7 min")
        #expect(TransitRules.minutesUntil(departure, now: late) == 7)
    }

    @Test func countdownFollowsTheInjectedClock() {
        let clock = TestClock(now)
        let departure = at(5 * 60)
        #expect(TransitRules.countdown(departure, now: clock.now, format: format) == "dans 5 min")
        clock.advance(by: 2 * 60 + 30)
        #expect(TransitRules.countdown(departure, now: clock.now, format: format) == "dans 2 min")
        clock.advance(by: 2 * 60)
        #expect(TransitRules.countdown(departure, now: clock.now, format: format) == "imminent")
    }

    // MARK: Regroupement

    @Test func groupsByLineAndDirectionInStableOrder() {
        let departures = [
            TisseoFixtures.departure(lineT1, to: "Palais de Justice", at: at(60), realTime: true),
            TisseoFixtures.departure(lineA, to: "Basso Cambo", at: at(120)),
            TisseoFixtures.departure(lineA, to: "Balma-Gramont", at: at(300)),
            TisseoFixtures.departure(lineA, to: "Basso Cambo", at: at(360)),
            TisseoFixtures.departure(bus14, to: "Marengo", at: at(30)),
            TisseoFixtures.departure(lineB, to: "Borderouge", at: at(500)),
        ]
        let groups = TransitRules.groups(departures, stops: [], now: now)
        #expect(groups.map { "\($0.line.shortName) \($0.destinationName)" } == [
            "A Balma-Gramont", "A Basso Cambo", "B Borderouge", "T1 Palais de Justice", "14 Marengo",
        ])
        #expect(groups[1].departures.map(\.date) == [at(120), at(360)])
    }

    @Test func groupsAreCappedAndDropPastDepartures() {
        let departures = (0..<6).map { TisseoFixtures.departure(lineA, to: "Basso Cambo", at: at(Double($0) * 180 - 60)) }
        let groups = TransitRules.groups(departures, stops: [], now: now)
        #expect(groups.count == 1)
        // -60 s écarté (plus de 30 s de retard), puis les trois suivants.
        #expect(groups[0].departures.map(\.date) == [at(120), at(300), at(480)])
        let lenient = TransitRules.groups([TisseoFixtures.departure(lineA, to: "Basso Cambo", at: at(-20))], stops: [], now: now)
        #expect(lenient.first?.departures.count == 1)
    }

    @Test func groupsFollowStopOrderAndChosenRoutes() {
        let second = TransitStop(id: "stop_area:SA_2", name: "Jean Jaurès")
        let departures = [
            TisseoFixtures.departure(lineB, to: "Ramonville", at: at(60), stop: second),
            TisseoFixtures.departure(lineA, to: "Basso Cambo", at: at(120)),
            TisseoFixtures.departure(lineA, to: "Balma-Gramont", at: at(180)),
            TisseoFixtures.departure(lineT1, to: "Palais de Justice", at: at(240)),
            TisseoFixtures.departure(lineA, to: "Basso Cambo", at: at(90), stop: TransitStop(id: "stop_area:OLD", name: "Ancien")),
        ]
        let chosenRoute = TransitRoute(line: lineA, destinationId: "stop_area:Basso Cambo", destinationName: "Basso Cambo")
        let stops = [
            TransitStopChoice(stop: TisseoFixtures.arenes, routes: [chosenRoute]),
            TransitStopChoice(stop: second),
        ]
        let groups = TransitRules.groups(departures, stops: stops, now: now)
        #expect(groups.map { "\($0.stopName) \($0.line.shortName) \($0.destinationName)" } == [
            "Arènes A Basso Cambo", "Jean Jaurès B Ramonville",
        ])
    }

    @Test func realTimeKindOfAGroup() {
        func group(_ flags: [Bool]) -> TransitGroup {
            TransitGroup(stopId: "s", stopName: "s", line: lineA, destinationName: "d",
                         departures: flags.map { TisseoFixtures.departure(lineA, to: "d", at: now, realTime: $0) })
        }
        #expect(group([true, true]).realTimeKind == .realTime)
        #expect(group([false, false]).realTimeKind == .theoretical)
        #expect(group([true, false]).realTimeKind == .mixed)
    }

    @Test func stopsListParameter() {
        let route = TransitRoute(line: lineA, destinationId: "stop_area:SA_206", destinationName: "Basso Cambo")
        let routeWithoutDestination = TransitRoute(line: lineT1, destinationId: "", destinationName: "Palais")
        let stops = [
            TransitStopChoice(stop: TisseoFixtures.arenes, routes: [route, routeWithoutDestination]),
            TransitStopChoice(stop: TransitStop(id: "stop_area:SA_1033", name: "Esquirol")),
        ]
        #expect(TransitRules.stopsList(stops) == "stop_area:SA_1520|line:61|stop_area:SA_206,stop_area:SA_1520|line:122,stop_area:SA_1033")
    }

    // MARK: Perturbations

    @Test func disruptionsAreFilteredByFollowedLines() throws {
        let messages = try TisseoParser.messages(Data(TisseoFixtures.messages.utf8))
        let relevant = TransitRules.relevantDisruptions(messages, lines: [TransitLine(id: "line:61", shortName: "A")])
        // Métro A et grève globale importante ; ni la ligne 21 ni l'événement normal.
        #expect(relevant.map(\.id) == ["531", "530"])
        #expect(relevant.allSatisfy { $0.importance == .important })
    }

    @Test func disruptionsMatchByShortNameWhenIdsDiffer() {
        let message = TransitDisruption(id: "1", title: "Ligne A", content: "", url: nil, importance: .normal,
                                        scope: "line", lines: [TransitLine(id: "", shortName: "a")])
        #expect(TransitRules.relevantDisruptions([message], lines: [lineA]).count == 1)
        #expect(TransitRules.relevantDisruptions([message], lines: [lineB]).isEmpty)
    }

    @Test func importantFirstThenTitle() {
        let normal = TransitDisruption(id: "1", title: "A normal", content: "", url: nil, importance: .normal, scope: "line", lines: [lineA])
        let important = TransitDisruption(id: "2", title: "Z important", content: "", url: nil, importance: .important, scope: "line", lines: [lineA])
        let duplicate = normal
        #expect(TransitRules.relevantDisruptions([normal, important, duplicate], lines: [lineA]).map(\.id) == ["2", "1"])
    }

    @Test func followedLinesMergeChoicesAndDepartures() {
        let route = TransitRoute(line: lineB, destinationId: "x", destinationName: "x")
        let stops = [TransitStopChoice(stop: TisseoFixtures.arenes, routes: [route])]
        let departures = [
            TransitDeparture(stopId: TisseoFixtures.arenes.id, stopName: "Arènes", line: lineB, destinationId: "x",
                             destinationName: "x", date: now, isRealTime: false),
            TisseoFixtures.departure(lineT1, to: "y", at: now),
        ]
        #expect(TransitRules.followedLines(stops: stops, departures: departures).map(\.shortName) == ["B"])
        #expect(TransitRules.followedLines(stops: [], departures: departures).map(\.shortName) == ["B", "T1"])
    }

    // MARK: Démo

    @Test func demoDeparturesAreUpcomingAndRegular() {
        let departures = DemoTransitData.departures(at: DemoTransitData.defaultChoices, now: now, time: .paris)
        #expect(departures.count == 9)
        #expect(departures.allSatisfy { $0.date > now && $0.date < now.addingTimeInterval(3600) })
        let groups = TransitRules.groups(departures, stops: DemoTransitData.defaultChoices, now: now)
        #expect(groups.map(\.line.shortName) == ["A", "A", "T1"])
        #expect(groups.allSatisfy { $0.departures.count == 3 })
        #expect(groups.last?.realTimeKind == .realTime)
    }
}
