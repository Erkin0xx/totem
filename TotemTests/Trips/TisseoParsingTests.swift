import Foundation
import Testing
@testable import Totem

struct TisseoParsingTests {
    let time = TimeContext.paris

    @Test func schedulesGroupedByAreaAreRead() throws {
        let result = try TisseoParser.schedules(Data(TisseoFixtures.schedules.utf8), time: time)
        #expect(result.departures.count == 6)
        let first = try #require(result.departures.first)
        #expect(first.stopId == "stop_area:SA_1520")
        #expect(first.stopName == "Arènes")
        #expect(first.line.id == "line:61")
        #expect(first.line.shortName == "A")
        #expect(first.line.backgroundHex == "#E3001A")
        #expect(first.line.foregroundHex == "#FFFFFF")
        #expect(first.destinationId == "stop_area:SA_1408")
        #expect(first.destinationName == "Balma-Gramont")
        #expect(first.date == iso("2026-12-08T08:02:00+01:00"))
        #expect(first.isRealTime == false)
        #expect(result.expiresAt == iso("2026-12-08T08:01:00+01:00"))
    }

    @Test func departuresAreSortedAndRealTimeFlagsAccepted() throws {
        let result = try TisseoParser.schedules(Data(TisseoFixtures.schedules.utf8), time: time)
        #expect(result.departures.map(\.date) == result.departures.map(\.date).sorted())
        let tram = result.departures.filter { $0.line.shortName == "T1" }
        #expect(tram.count == 2)
        #expect(tram.allSatisfy { $0.isRealTime })
        // Heure sans secondes : « 2026-12-08 08:16 ».
        #expect(tram.last?.date == iso("2026-12-08T08:16:00+01:00"))
        #expect(tram.first?.date == iso("2026-12-08T08:07:12+01:00"))
    }

    @Test func documentationExampleWithRootStopAreasAndDestinationList() throws {
        let result = try TisseoParser.schedules(Data(TisseoFixtures.schedulesRootStopAreas.utf8), time: time)
        // La troisième date est illisible et écartée.
        #expect(result.departures.count == 2)
        #expect(result.departures.allSatisfy { $0.isRealTime })
        #expect(result.departures.first?.destinationName == "Basso Cambo")
        #expect(result.departures.first?.date == iso("2014-06-29T16:36:00+02:00"))
        #expect(result.expiresAt == nil)
    }

    @Test func emptyOrUnexpectedSchedulesGiveNothing() throws {
        #expect(try TisseoParser.schedules(Data("{}".utf8), time: time).departures.isEmpty)
        #expect(try TisseoParser.schedules(Data(#"{"departures":{"stopAreas":[]}}"#.utf8), time: time).departures.isEmpty)
        #expect(throws: (any Error).self) { try TisseoParser.schedules(Data("No key provided".utf8), time: time) }
    }

    @Test func routesAreUniqueAndOrdered() throws {
        let result = try TisseoParser.schedules(Data(TisseoFixtures.schedules.utf8), time: time)
        let routes = TisseoParser.routes(result.departures)
        #expect(routes.map { "\($0.line.shortName) \($0.destinationName)" } == [
            "A Balma-Gramont", "A Basso Cambo", "T1 Palais de Justice",
        ])
        #expect(routes.first?.destinationId == "stop_area:SA_1408")
    }

    @Test func placesKeepOnlyStopAreasOnce() throws {
        let stops = try TisseoParser.stops(Data(TisseoFixtures.places.utf8))
        #expect(stops == [
            TransitStop(id: "stop_area:SA_1033", name: "Esquirol", cityName: "TOULOUSE"),
            TransitStop(id: "stop_area:SA_1034", name: "Esquirol Mairie", cityName: "BALMA"),
        ])
    }

    @Test func placesAsPlainList() throws {
        let json = #"{"placesList":[{"id":"stop_area:SA_206","label":"Basso Cambo (TOULOUSE)","className":"stop"}]}"#
        #expect(try TisseoParser.stops(Data(json.utf8)) == [TransitStop(id: "stop_area:SA_206", name: "Basso Cambo", cityName: "TOULOUSE")])
    }

    @Test func messagesAreRead() throws {
        let messages = try TisseoParser.messages(Data(TisseoFixtures.messages.utf8))
        #expect(messages.map(\.id) == ["522", "530", "531", "532"])
        let deviation = messages[0]
        #expect(deviation.importance == .normal)
        #expect(deviation.scope == "line")
        #expect(deviation.lines.map(\.shortName) == ["21"])
        #expect(deviation.content == "Déviation à Colomiers En raison de travaux, la ligne 21 est déviée. Arrêts non desservis : Lautaret.")
        #expect(deviation.url == URL(string: "http://www.tisseo.fr/node/522"))
        let metro = messages[1]
        #expect(metro.importance == .important)
        #expect(metro.lines.map(\.id) == ["line:61"])
        #expect(metro.content == "Panne technique. Des bus relais sont mis en place.")
        #expect(messages[2].scope == "global")
        #expect(messages[2].lines.isEmpty)
    }

    @Test func parisDates() {
        #expect(TisseoParser.parseDate("2026-07-14 22:30", time: time) == iso("2026-07-14T22:30:00+02:00"))
        #expect(TisseoParser.parseDate("2026-12-08 08:02:30", time: time) == iso("2026-12-08T08:02:30+01:00"))
        #expect(TisseoParser.parseDate("2026-12-08", time: time) == nil)
        #expect(TisseoParser.parseDate("", time: time) == nil)
        #expect(TisseoParser.parseDate(nil, time: time) == nil)
    }

    @Test func colorsAndLabels() {
        #expect(TisseoParser.hexColor("#e46809") == "#E46809")
        #expect(TisseoParser.hexColor("00c62d") == "#00C62D")
        #expect(TisseoParser.hexColor("(0,198,45)") == nil)
        #expect(TisseoParser.hexColor(nil) == nil)
        #expect(TisseoParser.nameFromLabel("Jean Jaurès (TOULOUSE)") == "Jean Jaurès")
        #expect(TisseoParser.nameFromLabel("Arènes") == "Arènes")
        #expect(TisseoParser.cityFromLabel("Jean Jaurès (TOULOUSE)") == "TOULOUSE")
        #expect(TisseoParser.cleanText("  Un\n\ttexte <b>gras</b> &amp; propre ") == "Un texte gras & propre")
    }
}
