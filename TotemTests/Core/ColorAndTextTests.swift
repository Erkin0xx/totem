import Testing
@testable import Totem

struct ColorAndTextTests {
    @Test func inkFollowsLuminance() {
        #expect(ink(for: "#FFC46B") == .dark)
        #expect(ink(for: "#2B4C7E") == .light)
        #expect(ink(for: "pas une couleur") == .dark)
        #expect(ink(for: nil) == .dark)
    }

    @Test func hexRoundTrip() {
        #expect(RGBColor(hex: "#ff5c93")?.hex == "#FF5C93")
        #expect(RGBColor(hex: "#12345") == nil)
        #expect(RGBColor(hex: "123456") == nil)
    }

    @Test func matchKeyIgnoresCaseAndAccents() {
        #expect("  Entrée ".matchKey == "Entree".matchKey)
        #expect("CINÉMA".matchKey == "cinema")
        #expect("   ".nonEmptyTrimmed == nil)
        #expect(" Riz ".nonEmptyTrimmed == "Riz")
    }
}
