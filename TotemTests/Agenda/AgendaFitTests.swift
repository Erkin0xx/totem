import CoreGraphics
import Testing
@testable import Totem

struct AgendaFitTests {
    typealias Line = AgendaFit.Line

    private let event = Line(height: 32, isEvent: true)
    private let label = Line(height: 20, isEvent: false)

    private func fit(_ lines: [Line], available: CGFloat, maxEvents: Int = 4) -> AgendaFit.Result {
        AgendaFit.fit(lines, available: available, spacing: 4, maxEvents: maxEvents)
    }

    @Test func everythingFits() {
        // 32 + 4 + 20 + 4 + 32 = 92.
        #expect(fit([event, label, event], available: 92) == AgendaFit.Result(shownLines: 3, hiddenEvents: 0))
    }

    @Test func stopsOnAWholeLineAndCountsWhatIsLeft() {
        // Trois événements de 32 demandent 104 : dans 80, deux lignes (68) ; dans 103, toujours deux.
        #expect(fit([event, event, event], available: 80) == AgendaFit.Result(shownLines: 2, hiddenEvents: 1))
        #expect(fit([event, event, event], available: 103) == AgendaFit.Result(shownLines: 2, hiddenEvents: 1))
        #expect(fit([event, event, event], available: 104) == AgendaFit.Result(shownLines: 3, hiddenEvents: 0))
    }

    @Test func theWholeHeightGoesToTheList() {
        // Sans ligne « +N » à loger, la carte de nuit (environ 120 pt) montre aujourd'hui, « Demain » et deux
        // événements : 32 + 4 + 20 + 4 + 32 + 4 + 32 = 128 n'y tient pas, 92 oui.
        let lines = [event, label, event, event]
        #expect(fit(lines, available: 120) == AgendaFit.Result(shownLines: 3, hiddenEvents: 1))
        #expect(fit(lines, available: 128) == AgendaFit.Result(shownLines: 4, hiddenEvents: 0))
    }

    @Test func neverEndsOnAGroupTitle() {
        // « Demain » tiendrait, pas son premier événement : le titre n'est pas affiché seul.
        #expect(fit([event, label, event], available: 70) == AgendaFit.Result(shownLines: 1, hiddenEvents: 1))
    }

    @Test func atMostFourEventsEvenWithRoomToSpare() {
        #expect(fit(Array(repeating: event, count: 6), available: 1_000) == AgendaFit.Result(shownLines: 4, hiddenEvents: 2))
        #expect(fit(Array(repeating: event, count: 4), available: 1_000) == AgendaFit.Result(shownLines: 4, hiddenEvents: 0))
    }

    @Test func nothingFitsButEverythingIsCounted() {
        #expect(fit([event, event], available: 20) == AgendaFit.Result(shownLines: 0, hiddenEvents: 2))
        #expect(fit([], available: 100) == AgendaFit.Result(shownLines: 0, hiddenEvents: 0))
    }
}
