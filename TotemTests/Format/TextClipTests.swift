import Testing
@testable import Totem

struct TextClipTests {
    @Test func clipsEndOnAWholeWordFromLongestToShortest() {
        let clips = TextClip.wordClips("Refaire votre premier rendez-vous : même quartier.")
        #expect(clips == [
            "Refaire votre premier rendez-vous : même quartier.",
            "Refaire votre premier rendez-vous : même\u{2026}",
            "Refaire votre premier rendez-vous\u{2026}",
            "Refaire votre premier\u{2026}",
            "Refaire votre\u{2026}",
            "Refaire\u{2026}",
        ])
    }

    @Test func aTextLongerThanTheBudgetStartsWithItsFirstCutThatFits() {
        let clips = TextClip.wordClips("un deux trois quatre", maxCharacters: 10)
        #expect(clips == ["un deux\u{2026}", "un\u{2026}"])
    }

    @Test func onlyTheEndOfACutIsTrimmed() {
        #expect(TextClip.wordClips("« Bonjour, toi.\nÀ ce soir »") == [
            "« Bonjour, toi.\nÀ ce soir »",
            "« Bonjour, toi.\nÀ ce soir\u{2026}",
            "« Bonjour, toi.\nÀ ce\u{2026}",
            "« Bonjour, toi.\nÀ\u{2026}",
            "« Bonjour, toi\u{2026}",
            "« Bonjour\u{2026}",
        ])
    }

    @Test func emptyOrSingleWordText() {
        #expect(TextClip.wordClips("   ").isEmpty)
        #expect(TextClip.wordClips("Bisous") == ["Bisous"])
    }
}
