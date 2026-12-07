import Foundation
import Testing
@testable import Totem

struct HueSSEParserTests {
    @Test func parsesAMessageSplitInArbitraryChunks() {
        let stream = "id: 1652345678:0\ndata: [{\"type\":\"update\",\"data\":[]}]\n\n"
        let bytes = Array(stream.utf8)
        for size in [1, 2, 3, 7, 50] {
            var parser = HueSSEParser()
            var messages: [SSEMessage] = []
            var index = 0
            while index < bytes.count {
                let end = min(bytes.count, index + size)
                messages += parser.feed(Data(bytes[index..<end]))
                index = end
            }
            #expect(messages == [SSEMessage(id: "1652345678:0", event: nil, data: "[{\"type\":\"update\",\"data\":[]}]")], "morceaux de \(size)")
            #expect(parser.lastEventId == "1652345678:0")
        }
    }

    @Test func multipleDataLinesAreJoined() {
        var parser = HueSSEParser()
        let messages = parser.feed("data: premier\ndata:second\n\n")
        #expect(messages.map(\.data) == ["premier\nsecond"])
    }

    @Test func commentsAndEmptyBlocksAreIgnored() {
        var parser = HueSSEParser()
        #expect(parser.feed(": hi\n\n").isEmpty)
        #expect(parser.feed("\n\n\n").isEmpty)
        #expect(parser.feed("id: 7\n\n").isEmpty)
        #expect(parser.lastEventId == "7")
        #expect(parser.feed("event: maj\ndata: x\n\n") == [SSEMessage(id: "7", event: "maj", data: "x")])
    }

    @Test func handlesCRLFAcrossChunks() {
        var parser = HueSSEParser()
        var messages = parser.feed("data: a\r")
        messages += parser.feed("\ndata: b\r\n\r")
        messages += parser.feed("\n")
        #expect(messages.map(\.data) == ["a\nb"])
    }

    @Test func keepsMultibyteCharactersSplitAcrossChunks() {
        var parser = HueSSEParser()
        let bytes = Array("data: Entrée\n\n".utf8)
        let split = bytes.firstIndex(of: 0xC3)! + 1
        var messages = parser.feed(Data(bytes[..<split]))
        messages += parser.feed(Data(bytes[split...]))
        #expect(messages.map(\.data) == ["Entrée"])
    }
}

struct HueEventTests {
    typealias F = HueFixtures

    @Test func decodesContainers() {
        let data = """
        [{"creationtime":"2026-12-07T08:54:38Z","data":[{"id":"x","type":"light","on":{"on":true}}],"id":"e1","type":"update"},
         {"type":"inconnu","data":[]}]
        """
        let events = HueEvent.decode(data)
        #expect(events == [HueEvent(kind: .update, resources: [["id": "x", "type": "light", "on": ["on": true]]])])
        #expect(HueEvent.decode("pas du json").isEmpty)
    }

    @Test func updateMergesPartialState() throws {
        var resources = F.resources()
        let event = HueEvent(kind: .update, resources: [
            ["id": .string(F.colorLightId), "type": "light", "on": ["on": false], "dimming": ["brightness": 20.0]],
        ])
        let changed = resources.apply(event)
        #expect(changed)
        let light = try #require(HueMapping.lights(from: resources).first { $0.id == F.colorLightId })
        #expect(!light.isOn)
        #expect(light.brightness == 20)
        #expect(light.colorHex == "#FF0000")
        let changedAgain = resources.apply(event)
        #expect(!changedAgain)
    }

    @Test func connectivityUpdateChangesReachability() throws {
        var resources = F.resources()
        resources.apply(HueEvent(kind: .update, resources: [
            ["id": "6ec5432f-fb66-4b07-88de-bb0087a0e33d", "type": "zigbee_connectivity", "status": "connectivity_issue"],
        ]))
        let light = try #require(HueMapping.lights(from: resources).first { $0.id == F.colorLightId })
        #expect(!light.isReachable)
    }

    @Test func addAndDelete() {
        var resources = F.resources()
        resources.apply(HueEvent(kind: .add, resources: [
            ["id": "nouvelle", "type": "light", "metadata": ["name": "Applique"], "on": ["on": true], "dimming": ["brightness": 50]],
        ]))
        #expect(HueMapping.lights(from: resources).map(\.name) == ["Bureau", "Lampadaire", "Applique", "Prise"])
        resources.apply(HueEvent(kind: .delete, resources: [["id": .string(F.whiteLightId), "type": "light"]]))
        #expect(!HueMapping.lights(from: resources).contains { $0.id == F.whiteLightId })
    }

    @Test func unknownResourcesAndTypesAreIgnored() {
        var resources = F.resources()
        let before = resources
        let ghost = resources.apply(HueEvent(kind: .update, resources: [["id": "fantome", "type": "light", "on": ["on": true]]]))
        let sensor = resources.apply(HueEvent(kind: .update, resources: [["id": "capteur", "type": "motion", "motion": ["motion": true]]]))
        #expect(!ghost && !sensor)
        #expect(resources == before)
    }

    @Test func roomChildrenArraysAreReplaced() {
        var resources = F.resources()
        resources.apply(HueEvent(kind: .update, resources: [
            ["id": .string(F.roomId), "type": "room", "children": [["rid": .string(F.colorDeviceId), "rtype": "device"]]],
        ]))
        let lights = HueMapping.lights(from: resources)
        #expect(lights.first { $0.id == F.whiteLightId }?.roomId == nil)
        #expect(lights.first { $0.id == F.colorLightId }?.roomId == F.roomId)
    }

    @Test func deepMerge() {
        let base: HueJSON = ["a": ["b": 1, "c": [1, 2]], "d": "x"]
        #expect(base.merging(["a": ["c": [3]]]) == ["a": ["b": 1, "c": [3]], "d": "x"])
        #expect(base.merging(["e": nil]) == ["a": ["b": 1, "c": [1, 2]], "d": "x", "e": nil])
    }
}
