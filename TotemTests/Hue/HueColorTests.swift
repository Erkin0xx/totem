import Foundation
import Testing
@testable import Totem

struct HueColorTests {
    @Test func hexToXyPrimaries() throws {
        #expect(HueColor.hexToXy("#FF0000") == HueXY(x: 0.64, y: 0.33))
        #expect(HueColor.hexToXy("#00FF00") == HueXY(x: 0.3, y: 0.6))
        #expect(HueColor.hexToXy("#0000FF") == HueXY(x: 0.15, y: 0.06))
        let white = try #require(HueColor.hexToXy("#FFFFFF"))
        #expect(abs(white.x - 0.3127) < 0.001)
        #expect(abs(white.y - 0.329) < 0.001)
    }

    @Test func hexToXyIgnoresBrightnessAndHandlesBlack() {
        #expect(HueColor.hexToXy("#800000") == HueColor.hexToXy("#FF0000"))
        #expect(HueColor.hexToXy("#000000") == HueXY.d65)
        #expect(HueColor.hexToXy("rouge") == nil)
    }

    @Test(arguments: ["#FF0000", "#00FF00", "#0000FF", "#FFC46B", "#FF5C93", "#F6CE7E"])
    func roundTripKeepsTheHue(hex: String) throws {
        let source = try #require(RGBColor(hex: hex))
        let xy = try #require(HueColor.hexToXy(hex))
        let back = try #require(RGBColor(hex: HueColor.xyToHex(xy)))
        let peak = max(source.red, source.green, source.blue)
        for (original, converted) in [(source.red, back.red), (source.green, back.green), (source.blue, back.blue)] {
            #expect(abs(original / peak * 255 - converted * 255) <= 3, "\(hex) -> \(back.hex)")
        }
    }

    @Test func xyToHexEdgeCases() throws {
        let mid = try #require(RGBColor(hex: HueColor.xyToHex(HueXY(x: 0.4, y: 0.4))))
        #expect(max(mid.red, mid.green, mid.blue) == 1)
        #expect(HueColor.xyToHex(HueXY(x: 0.6915, y: 0.3083)) == "#FF0000")
        #expect(HueColor.xyToHex(HueXY(x: 0.3, y: 0)) == "#FFFFFF")
    }

    @Test func clampMirek() {
        #expect(HueColor.clampMirek(100) == 153)
        #expect(HueColor.clampMirek(800) == 500)
        #expect(HueColor.clampMirek(300.4) == 300)
        #expect(HueColor.kelvin(mirek: 250) == 4000)
    }

    @Test func mirekToHex() throws {
        let warm = try #require(RGBColor(hex: HueColor.mirekToHex(500)))
        #expect(warm.red == 1)
        #expect(warm.blue * 255 < 100)
        let cold = try #require(RGBColor(hex: HueColor.mirekToHex(153)))
        #expect(cold.red * 255 > 240)
        #expect(cold.blue * 255 > 240)
        let middle = HueColor.mirekToHex(370)
        #expect(middle.wholeMatch(of: /#[0-9A-F]{6}/) != nil)
    }

    @Test func sameAndCloseColors() {
        #expect(HueColor.sameColor("#ffc46b", "#FFC46B"))
        #expect(!HueColor.sameColor(nil, "#FFC46B"))
        let roundTrip = HueColor.xyToHex(HueColor.hexToXy("#FFC46B")!)
        #expect(HueColor.isClose(roundTrip, "#FFC46B"))
        #expect(!HueColor.isClose("#5AA9FF", "#FFC46B"))
    }

    @Test func inkOnLampColors() {
        #expect(ink(for: "#FFC46B") == .dark)
        #expect(ink(for: "#2B4C7E") == .light)
        #expect(ink(for: "invalide") == .dark)
    }
}
