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

    @Test func glassIsAutomaticByDefaultAndTheOldFlatSettingMeansFlat() throws {
        #expect(StyleSettings().glass == .automatic)
        let old = try JSONCoding.decoder.decode(StyleSettings.self, from: Data(#"{"themeId":"maison"}"#.utf8))
        #expect(old.glass == .automatic)
        #expect(Theme.resolve(old).materials.usesBlur)

        let legacyFlat = try JSONCoding.decoder.decode(StyleSettings.self,
                                                       from: Data(#"{"themeId":"maison","flatGlass":true}"#.utf8))
        #expect(legacyFlat.glass == .flat)
        #expect(!Theme.resolve(legacyFlat).materials.usesBlur)
        let unknown = try JSONCoding.decoder.decode(StyleSettings.self, from: Data(#"{"glass":"verre"}"#.utf8))
        #expect(unknown.glass == .automatic)

        var style = StyleSettings()
        style.glass = .frosted
        let data = try JSONCoding.encoder.encode(style)
        #expect(!String(decoding: data, as: UTF8.self).contains("flatGlass"))
        #expect(try JSONCoding.decoder.decode(StyleSettings.self, from: data).glass == .frosted)
    }

    @Test func panelsInScrollingContentAreFlat() {
        #expect(GlassRules.panelBlurs(themeBlurs: true, isScrolling: false))
        #expect(!GlassRules.panelBlurs(themeBlurs: true, isScrolling: true))
        #expect(!GlassRules.panelBlurs(themeBlurs: false, isScrolling: false))
    }

    @Test func automaticGlassFallsBackToFlatWhenTheDeviceAsks() {
        #expect(GlassRules.usesBlur(.automatic, device: .nominal))
        #expect(GlassRules.usesBlur(.automatic, device: GlassDeviceState(thermalState: .fair)))
        #expect(!GlassRules.usesBlur(.automatic, device: GlassDeviceState(reduceTransparency: true)))
        #expect(!GlassRules.usesBlur(.automatic, device: GlassDeviceState(lowPowerMode: true)))
        #expect(!GlassRules.usesBlur(.automatic, device: GlassDeviceState(thermalState: .serious)))
        #expect(!GlassRules.usesBlur(.automatic, device: GlassDeviceState(thermalState: .critical)))
        // Un choix explicite l'emporte sur l'appareil.
        #expect(GlassRules.usesBlur(.frosted, device: GlassDeviceState(reduceTransparency: true)))
        #expect(!GlassRules.usesBlur(.flat, device: .nominal))
        var style = StyleSettings()
        style.glass = .automatic
        #expect(!Theme.resolve(style, device: GlassDeviceState(lowPowerMode: true)).materials.usesBlur)
    }

    @Test func baseHasNoBrandAccent() {
        let accent = Theme.base.colors.accent.resolve(in: EnvironmentValues())
        #expect(accent.red == accent.green)
        #expect(accent.green == accent.blue)
        #expect(Theme.base.colorScheme == .dark)
    }

    @Test func backdropTextureIsDarkAndReproducible() {
        // 128 x 96 px pour un écran de 1024 x 768 pt.
        let first = BackdropTexture.pixels(widthPx: 128, heightPx: 96, scale: 0.125)
        #expect(first.count == 128 * 96)
        #expect(first == BackdropTexture.pixels(widthPx: 128, heightPx: 96, scale: 0.125))
        #expect(first != BackdropTexture.pixels(widthPx: 128, heightPx: 96, scale: 0.125, seed: 42))
        let mean = Double(first.reduce(0) { $0 + Int($1) }) / Double(first.count)
        #expect(mean > 8 && mean < 18)
        #expect((first.max() ?? 255) < 43)
        #expect(BackdropTexture.makeImage(first, width: 128, height: 96)?.width == 128)
        #expect(BackdropTexture.makeImage(first, width: 64, height: 96) == nil)
    }

    @Test func backdropGlowsSitBehindTheClockAndCornersStayBlack() {
        #expect(BackdropTexture.level(x: 260, y: 100) >= 34)
        #expect((12...16).contains(BackdropTexture.level(x: 512, y: 384)))
        #expect(BackdropTexture.level(x: 0, y: 768) <= 4)
        #expect(BackdropTexture.level(x: 1024, y: 0) <= 4)
        #expect(BackdropTexture.level(x: 260, y: 100, grain: 3) == BackdropTexture.level(x: 260, y: 100) + 3)
    }

    @Test func secondaryAndTertiaryTextKeepAAOnTheBrightestCard() {
        let card = Color(hex: 0x242427)
        #expect(contrast(Theme.base.colors.text, card) >= 15)
        #expect(contrast(Theme.base.colors.textMuted, card) >= 6.5)
        #expect(contrast(Theme.base.colors.textTertiary, card) >= 4.5)
        #expect(contrast(Theme.base.colors.danger, card) >= 4.5)
        #expect(contrast(Theme.base.colors.warning, card) >= 4.5)
        #expect(contrast(Theme.base.colors.positive, card) >= 4.5)
    }

    private func contrast(_ a: Color, _ b: Color) -> Double {
        func luminance(_ color: Color) -> Double {
            let resolved = color.resolve(in: EnvironmentValues())
            func channel(_ value: Float) -> Double {
                let c = Double(value)
                return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(resolved.red) + 0.7152 * channel(resolved.green) + 0.0722 * channel(resolved.blue)
        }
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
