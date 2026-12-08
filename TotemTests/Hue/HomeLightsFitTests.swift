import CoreGraphics
import Testing
@testable import Totem

struct HomeLightsFitTests {
    // Carte de 546,9 pt en remplissage compact : 514,9 de large ; 130 pt pour les tuiles dans 290.
    @Test func fiveOrSixRoomsHoldOnTwoWholeRows() {
        for count in [5, 6] {
            let grid = HomeLightsFit.tileGrid(count: count, width: 514.9, height: 130, minWidth: 150, tileHeight: 60,
                                              spacing: 10)
            #expect(grid == .init(columns: 3, visibleRows: 2, height: 130))
        }
    }

    @Test func aShortAreaShowsOnlyWholeRows() {
        // 122 pt ne laissent pas deux rangées : une seule, entière, les autres défilent.
        let grid = HomeLightsFit.tileGrid(count: 6, width: 514.9, height: 122, minWidth: 150, tileHeight: 60, spacing: 10)
        #expect(grid.visibleRows == 1)
        #expect(grid.height == 60)
        let wide = HomeLightsFit.tileGrid(count: 5, width: 936, height: 300, minWidth: 150, tileHeight: 60, spacing: 10)
        #expect(wide == .init(columns: 5, visibleRows: 1, height: 60))
    }

    @Test func scenesThatDoNotFitLeaveRoomForMore() {
        let widths: [CGFloat] = [96, 110, 104, 110, 96]
        #expect(HomeLightsFit.visibleScenes(widths: widths, available: 600, spacing: 12, moreWidth: 96) == 5)
        // 96 + 12 + 110 + 12 + 104 + 12 + « … » 96 = 442 ; la quatrième ne tient plus.
        #expect(HomeLightsFit.visibleScenes(widths: widths, available: 450, spacing: 12, moreWidth: 96) == 3)
        #expect(HomeLightsFit.visibleScenes(widths: widths, available: 100, spacing: 12, moreWidth: 96) == 0)
    }
}
