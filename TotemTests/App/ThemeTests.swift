import Foundation
import SwiftUI
import Testing
@testable import Totem

struct ThemeTests {
    @Test func maisonClaireLeftTheListAndFallsBackToTheBase() throws {
        #expect(Theme.all.map(\.id) == [Theme.base.id])
        #expect(!Theme.all.contains { $0.id == "maison-claire" })

        let json = #"{"style":{"themeId":"maison-claire"}}"#
        let settings = try JSONCoding.decoder.decode(TotemSettings.self, from: Data(json.utf8))
        let theme = Theme.resolve(settings.style)
        #expect(theme.id == Theme.base.id)
        #expect(theme.layout == .base)
        #expect(Theme.resolve("inconnu").id == Theme.base.id)
    }

    @Test func flatFallbackIsOffByDefaultAndSurvivesOldSettings() throws {
        #expect(StyleSettings().flatGlass == false)
        let old = try JSONCoding.decoder.decode(StyleSettings.self, from: Data(#"{"themeId":"maison"}"#.utf8))
        #expect(old.flatGlass == false)
        #expect(Theme.resolve(old).materials.usesBlur)

        var style = StyleSettings()
        style.flatGlass = true
        let decoded = try JSONCoding.decoder.decode(StyleSettings.self, from: JSONCoding.encoder.encode(style))
        #expect(decoded.flatGlass)
        #expect(!Theme.resolve(decoded).materials.usesBlur)
    }

    @Test func baseHasNoBrandAccent() {
        let accent = Theme.base.colors.accent.resolve(in: EnvironmentValues())
        #expect(accent.red == accent.green)
        #expect(accent.green == accent.blue)
        #expect(Theme.base.colorScheme == .dark)
    }

    @Test func backdropTextureIsDarkAndReproducible() {
        let first = BackdropTexture.pixels(width: 128, height: 96)
        #expect(first.count == 128 * 96)
        #expect(first == BackdropTexture.pixels(width: 128, height: 96))
        let mean = Double(first.reduce(0) { $0 + Int($1) }) / Double(first.count)
        #expect(mean < 20)
        #expect((first.max() ?? 255) < 40)
        #expect(Set(first).count > 4)
        #expect(BackdropTexture.makeImage(first, width: 128, height: 96)?.width == 128)
        #expect(BackdropTexture.makeImage(first, width: 64, height: 96) == nil)
    }
}
