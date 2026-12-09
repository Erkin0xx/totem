import CoreGraphics
import Testing
@testable import Totem

struct HomeLightsFitTests {
    @Test func theGeneralSwitchAppearsBeyondFourRooms() {
        #expect(!HomeLightsFit.showsGeneralSwitch(roomCount: 2))
        #expect(!HomeLightsFit.showsGeneralSwitch(roomCount: 4))
        #expect(HomeLightsFit.showsGeneralSwitch(roomCount: 5))
    }

    @Test func theCardTakesTheHeightOfItsRooms() {
        // Lignes de 60 espacées de 4 : deux pièces, 124 pt ; sans hauteur imposée, toutes.
        #expect(HomeLightsFit.rowsHeight(count: 2, height: nil, rowHeight: 60, spacing: 4) == 124)
        #expect(HomeLightsFit.rowsHeight(count: 5, height: nil, rowHeight: 60, spacing: 4) == 316)
        // Une hauteur plus grande ne les étire pas.
        #expect(HomeLightsFit.rowsHeight(count: 2, height: 300, rowHeight: 60, spacing: 4) == 124)
        // Une hauteur plus petite : les lignes entières qui tiennent.
        #expect(HomeLightsFit.rowsHeight(count: 5, height: 200, rowHeight: 60, spacing: 4) == 188)
    }

    @Test func onlyWholeRowsAndTheLastOneLeadsToThePlan() {
        #expect(HomeLightsFit.rowCapacity(height: 188, rowHeight: 60, spacing: 4) == 3)
        #expect(HomeLightsFit.rowCapacity(height: 187, rowHeight: 60, spacing: 4) == 2)
        #expect(HomeLightsFit.rowCapacity(height: 10, rowHeight: 60, spacing: 4) == 1)
        #expect(HomeLightsFit.rowsHeight(count: 2, height: .infinity, rowHeight: 60, spacing: 4) == 124)
        #expect(HomeLightsFit.visibleRooms(count: 2, capacity: 3) == (2, 0))
        #expect(HomeLightsFit.visibleRooms(count: 3, capacity: 3) == (3, 0))
        // Cinq pièces pour trois lignes : deux pièces, puis « Autres pièces » pour les trois qui restent.
        #expect(HomeLightsFit.visibleRooms(count: 5, capacity: 3) == (2, 3))
    }
}
