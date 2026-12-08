import CoreGraphics
import Testing
@testable import Totem

struct AgendaFitTests {
    typealias Line = AgendaFit.Line

    private let event = Line(height: 32, isEvent: true)
    private let label = Line(height: 20, isEvent: false)

    private func fit(_ lines: [Line], available: CGFloat, maxEvents: Int = 4) -> AgendaFit.Result {
        AgendaFit.fit(lines, available: available, spacing: 4, moreHeight: 20, maxEvents: maxEvents)
    }

    @Test func everythingFitsWithoutMore() {
        // 32 + 4 + 20 + 4 + 32 = 92.
        #expect(fit([event, label, event], available: 92) == AgendaFit.Result(shownLines: 3, hiddenEvents: 0))
    }

    @Test func stopsOnAWholeLineAndCountsWhatIsLeft() {
        // Trois événements de 32 demandent 104. Dans 80 : une ligne et « +2 » (32 + 4 + 20 = 56 ; une deuxième
        // ligne et son « +1 » demanderaient 92). Dans 96 : deux lignes et « +1 ».
        #expect(fit([event, event, event], available: 80) == AgendaFit.Result(shownLines: 1, hiddenEvents: 2))
        #expect(fit([event, event, event], available: 96) == AgendaFit.Result(shownLines: 2, hiddenEvents: 1))
    }

    @Test func neverEndsOnAGroupTitle() {
        // « Demain » tiendrait avec le « +N », mais pas son premier événement : le titre n'est pas affiché seul.
        let result = fit([event, label, event, event], available: 99)
        #expect(result == AgendaFit.Result(shownLines: 1, hiddenEvents: 2))
    }

    @Test func keepsTheGroupTitleWithItsFirstEvent() {
        // 32 + 4 + 20 + 4 + 32 + 4 + 20 = 116 : aujourd'hui, « Demain », un événement, « +1 ».
        let result = fit([event, label, event, event], available: 119)
        #expect(result == AgendaFit.Result(shownLines: 3, hiddenEvents: 1))
    }

    @Test func atMostFourEventsEvenWithRoomToSpare() {
        let lines = Array(repeating: event, count: 6)
        #expect(fit(lines, available: 1_000) == AgendaFit.Result(shownLines: 4, hiddenEvents: 2))
        #expect(fit(Array(repeating: event, count: 4), available: 1_000)
                == AgendaFit.Result(shownLines: 4, hiddenEvents: 0))
    }

    @Test func onlyTheMoreLineWhenNoEventFits() {
        #expect(fit([event, event], available: 24) == AgendaFit.Result(shownLines: 0, hiddenEvents: 2))
        #expect(fit([event, event], available: 10) == AgendaFit.Result(shownLines: 0, hiddenEvents: 0))
    }

    @Test func emptyListShowsNothing() {
        #expect(fit([], available: 100) == AgendaFit.Result(shownLines: 0, hiddenEvents: 0))
    }
}
