import Foundation
import Testing
@testable import Totem

struct HueMappingTests {
    typealias F = HueFixtures

    @Test func lightsAreSortedByRoomThenName() {
        let lights = HueMapping.lights(from: F.resources())
        #expect(lights.map(\.name) == ["Bureau", "Lampadaire", "Prise"])
    }

    @Test func colorLightIsFullyMapped() throws {
        let light = try #require(HueMapping.lights(from: F.resources()).first { $0.id == F.colorLightId })
        #expect(light == Light(
            id: F.colorLightId, name: "Lampadaire", roomId: F.roomId, roomName: "Salon",
            isOn: true, brightness: 70, colorHex: "#FF0000", mirek: nil,
            supportsColor: true, supportsTemperature: true, supportsDimming: true, isReachable: true,
            effects: [.candle, .fire, .sparkle, .sunrise, .sunset], activeEffect: nil
        ))
    }

    @Test func whiteLightUsesItsMirek() throws {
        let light = try #require(HueMapping.lights(from: F.resources()).first { $0.id == F.whiteLightId })
        #expect(light.roomName == "Salon")
        #expect(!light.isOn)
        #expect(light.brightness == 1)
        #expect(light.mirek == 366)
        #expect(!light.supportsColor)
        #expect(light.supportsTemperature)
        #expect(!light.isReachable)
        #expect(light.colorHex?.wholeMatch(of: /#FF[0-9A-F]{4}/) != nil)
    }

    @Test func plugWithoutRoomOrDimming() throws {
        let light = try #require(HueMapping.lights(from: F.resources()).first { $0.id == F.orphanLightId })
        #expect(light.name == "Prise")
        #expect(light.roomId == nil)
        #expect(light.roomName == nil)
        #expect(light.brightness == 100)
        #expect(light.colorHex == nil)
        #expect(light.mirek == nil)
        #expect(!light.supportsColor && !light.supportsTemperature && !light.supportsDimming)
        #expect(light.isReachable)
    }

    @Test func roomFoundThroughOwnerWithoutDevices() {
        let lights = HueMapping.lights(from: F.resources(skipping: ["device"]))
        #expect(lights.first { $0.id == F.colorLightId }?.roomId == F.roomId)
    }

    @Test func missingConnectivityMeansReachable() {
        let lights = HueMapping.lights(from: F.resources(skipping: ["zigbee_connectivity"]))
        #expect(lights.allSatisfy { $0.isReachable })
    }

    @Test func roomsZonesScenesAndHomeGroup() {
        let resources = F.resources()
        #expect(HueMapping.rooms(from: resources) == [Room(id: F.roomId, name: "Salon", groupedLightId: F.roomGroupId)])
        #expect(HueMapping.scenes(from: resources) == [
            HueScene(id: F.sceneId, name: "Soirée", roomId: F.roomId, roomName: "Salon"),
            HueScene(id: F.zoneSceneId, name: "Etage", roomId: nil, roomName: nil),
        ])
        #expect(HueMapping.zones(from: resources).map(\.lightIds) == [[F.colorLightId]])
        #expect(HueMapping.homeGroupId(from: resources) == F.homeGroupId)
        #expect(HueMapping.homeGroupId(from: F.resources(skipping: ["bridge_home"])) == F.homeGroupId)
    }

    @Test func itemsWithoutIdAreIgnored() throws {
        var resources = HueResources()
        let ignored = resources.replace("light", with: HueEnvelope.data(try HueJSON.parse(F.lights)))
        #expect(ignored == 1)
        #expect(resources.list("light").count == 3)
    }

    // MARK: patchToClip

    @Test func patchToClipTranslatesEveryField() throws {
        let body = try HueMapping.patchToClip(LightPatch(on: true, brightness: 42, colorHex: "#FF0000", transitionMs: 400),
                                              supportsColor: true, supportsTemperature: true)
        #expect(body == ["on": ["on": true], "dimming": ["brightness": 42], "color": ["xy": ["x": 0.64, "y": 0.33]], "dynamics": ["duration": 400]])
        let blue = try HueMapping.patchToClip(LightPatch(colorHex: "#0000FF"), supportsColor: true, supportsTemperature: true)
        #expect(blue == ["color": ["xy": ["x": 0.15, "y": 0.06]]])
    }

    @Test func patchToClipClampsMirek() throws {
        let high = try HueMapping.patchToClip(LightPatch(mirek: 900), supportsColor: false, supportsTemperature: true)
        let low = try HueMapping.patchToClip(LightPatch(mirek: 10), supportsColor: false, supportsTemperature: true)
        #expect(high == ["color_temperature": ["mirek": 500]])
        #expect(low == ["color_temperature": ["mirek": 153]])
    }

    @Test func colorWinsOverTemperature() throws {
        let body = try HueMapping.patchToClip(LightPatch(colorHex: "#00FF00", mirek: 300), supportsColor: true, supportsTemperature: true)
        #expect(body["color"] != nil)
        #expect(body["color_temperature"] == nil)
    }

    @Test func patchToClipRefusesUnsupported() {
        #expect(throws: HueError.colorUnsupported) {
            try HueMapping.patchToClip(LightPatch(colorHex: "#00FF00"), supportsColor: false, supportsTemperature: true)
        }
        #expect(throws: HueError.temperatureUnsupported) {
            try HueMapping.patchToClip(LightPatch(mirek: 300), supportsColor: false, supportsTemperature: false)
        }
    }

    @Test func bodiesAreSerializedCompactly() {
        let text = String(decoding: HueMapping.groupBody(LightPatch(on: false)).encoded(), as: UTF8.self)
        #expect(text == #"{"on":{"on":false}}"#)
        #expect(String(decoding: HueMapping.sceneRecallBody.encoded(), as: UTF8.self) == #"{"recall":{"action":"active"}}"#)
        #expect(String(decoding: HueMapping.groupBody(LightPatch(brightness: 42)).encoded(), as: UTF8.self) == #"{"dimming":{"brightness":42}}"#)
    }

    @Test func effectBodies() {
        #expect(HueMapping.effectBody(.candle) == ["effects": ["effect": "candle"]])
        #expect(HueMapping.effectBody(.sunrise) == ["timed_effects": ["effect": "sunrise", "duration": .number(Double(HueMapping.timedEffectDurationMs))]])
        #expect(HueMapping.stopEffectBody(timed: false) == ["effects": ["effect": "no_effect"]])
        #expect(HueMapping.blinkBody == ["alert": ["action": "breathe"]])
    }

    // MARK: applyLightPatch

    @Test func applyLightPatchComputesExpectedState() throws {
        let light = try #require(HueMapping.lights(from: F.resources()).first { $0.id == F.colorLightId })
        let next = HueMapping.applyLightPatch(LightPatch(on: false, brightness: 12, mirek: 250, transitionMs: 200), to: light)
        #expect(!next.isOn)
        #expect(next.brightness == 12)
        #expect(next.mirek == 250)
        #expect(next.colorHex != light.colorHex)
        let colored = HueMapping.applyLightPatch(LightPatch(colorHex: "#abcdef"), to: light)
        #expect(colored.colorHex == "#ABCDEF")
        #expect(colored.mirek == nil)
        #expect(light.isOn)
        #expect(light.brightness == 70)
    }

    @Test func expectedStateAfterBodyMatchesTheMapping() throws {
        var resources = F.resources()
        let body = try HueMapping.patchToClip(LightPatch(on: true, brightness: 80, mirek: 250), supportsColor: true, supportsTemperature: true)
        resources.merge(HueMapping.expectedState(after: body), into: "light", id: F.colorLightId)
        let light = try #require(HueMapping.lights(from: resources).first { $0.id == F.colorLightId })
        #expect(light.mirek == 250)
        #expect(light.brightness == 80)
        #expect(HueColor.isClose(light.colorHex, HueColor.mirekToHex(250)))
    }

    @Test func effectCommandsUpdateTheCachedStatusWithoutEvents() throws {
        var resources = F.resources()
        resources.merge(HueMapping.expectedState(after: HueMapping.effectBody(.fire)), into: "light", id: F.colorLightId)
        var light = try #require(HueMapping.lights(from: resources).first { $0.id == F.colorLightId })
        #expect(light.activeEffect == .fire)
        #expect(light.effects.contains(.candle))
        resources.merge(HueMapping.expectedState(after: HueMapping.stopEffectBody(timed: false)), into: "light", id: F.colorLightId)
        light = try #require(HueMapping.lights(from: resources).first { $0.id == F.colorLightId })
        #expect(light.activeEffect == nil)
        #expect(light.effects.contains(.fire))
    }

    @Test func patchesMergeFieldByField() {
        let merged = LightPatch(on: true, brightness: 10, mirek: 300).merged(with: LightPatch(brightness: 60, colorHex: "#FF0000"))
        #expect(merged == LightPatch(on: true, brightness: 60, colorHex: "#FF0000"))
        let back = merged.merged(with: LightPatch(mirek: 200))
        #expect(back.colorHex == nil && back.mirek == 200)
    }

    @Test func hostNormalization() {
        #expect(HueHost.normalize(" https://192.168.1.20/ ") == "192.168.1.20")
        #expect(HueHost.normalize("Philips-hue.local") == "philips-hue.local")
        #expect(HueHost.normalize("192.168.1.300") == nil)
        #expect(HueHost.normalize("192.168.1") == nil)
        #expect(HueHost.normalize("pont hue") == nil)
        #expect(HueHost.normalize("") == nil)
    }
}
