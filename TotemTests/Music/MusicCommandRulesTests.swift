import Testing
@testable import Totem

struct MusicCommandRulesTests {
    @Test func playingNeedsAccessAndSomethingToPlay() throws {
        #expect(throws: MusicError.notAuthorized) {
            try MusicCommandRules.check(.play, authorization: .denied, hasQueue: true)
        }
        #expect(throws: MusicError.nothingQueued) {
            try MusicCommandRules.check(.play, authorization: .authorized, hasQueue: false)
        }
        #expect(throws: MusicError.nothingQueued) {
            try MusicCommandRules.check(.next, authorization: .authorized, hasQueue: false)
        }
        try MusicCommandRules.check(.play, authorization: .authorized, hasQueue: true)
    }

    @Test func pausingSilenceIsHarmless() throws {
        try MusicCommandRules.check(.pause, authorization: .authorized, hasQueue: false)
        #expect(throws: MusicError.notAuthorized) {
            try MusicCommandRules.check(.pause, authorization: .notDetermined, hasQueue: false)
        }
    }
}
