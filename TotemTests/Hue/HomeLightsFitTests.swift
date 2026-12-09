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
        // 122 pt ne laissent pas deux rangées : une seule, entière.
        let grid = HomeLightsFit.tileGrid(count: 6, width: 514.9, height: 122, minWidth: 150, tileHeight: 60, spacing: 10)
        #expect(grid.visibleRows == 1)
        #expect(grid.height == 60)
        let wide = HomeLightsFit.tileGrid(count: 5, width: 936, height: 300, minWidth: 150, tileHeight: 60, spacing: 10)
        #expect(wide == .init(columns: 2, visibleRows: 3, height: 200))
    }

    @Test func atNightTheFullWidthCardSpreadsRoomsOverTheRowsThatFit() {
        // Carte de 884 pt en remplissage compact : 852 de large, 140 pt pour les tuiles. Cinq tuiles sur une
        // rangée laissaient 80 pt vides ; sur deux rangées de trois, il n'en reste que 10.
        let grid = HomeLightsFit.tileGrid(count: 5, width: 852, height: 140, minWidth: 140, tileHeight: 60, spacing: 10)
        #expect(grid == .init(columns: 3, visibleRows: 2, height: 130))
        #expect(HomeLightsFit.visibleTiles(count: 5, grid: grid) == (5, 0))
        // Trop de pièces pour les rangées : toutes les colonnes possibles, puis « +N ».
        let many = HomeLightsFit.tileGrid(count: 12, width: 852, height: 140, minWidth: 140, tileHeight: 60, spacing: 10)
        #expect(many == .init(columns: 5, visibleRows: 2, height: 130))
        #expect(HomeLightsFit.visibleTiles(count: 12, grid: many) == (9, 3))
    }

    @Test func threeColumnsOf140HoldSixRoomsInTheWideSlot() {
        // Emplacement large de 500 pt en remplissage compact : 468 pt, trois tuiles de 149 pt.
        let grid = HomeLightsFit.tileGrid(count: 6, width: 468, height: 130, minWidth: 140, tileHeight: 60, spacing: 10)
        #expect(grid == .init(columns: 3, visibleRows: 2, height: 130))
        #expect(HomeLightsFit.visibleTiles(count: 6, grid: grid) == (6, 0))
    }

    @Test func roomsBeyondTheGridEndOnAMoreTile() {
        let grid = HomeLightsFit.TileGrid(columns: 3, visibleRows: 2, height: 130)
        #expect(HomeLightsFit.visibleTiles(count: 5, grid: grid) == (5, 0))
        // Sept pièces dans six places : cinq tuiles et « +2 ».
        #expect(HomeLightsFit.visibleTiles(count: 7, grid: grid) == (5, 2))
        #expect(HomeLightsFit.visibleTiles(count: 10, grid: grid) == (5, 5))
        let one = HomeLightsFit.TileGrid(columns: 1, visibleRows: 1, height: 60)
        #expect(HomeLightsFit.visibleTiles(count: 3, grid: one) == (0, 3))
    }

    @Test func scenesThatDoNotFitLeaveRoomForMore() {
        let widths: [CGFloat] = [96, 110, 104, 110, 96]
        #expect(HomeLightsFit.visibleScenes(widths: widths, available: 600, spacing: 12, moreWidth: 96) == 5)
        // 96 + 12 + 110 + 12 + 104 + 12 + « … » 96 = 442 ; la quatrième ne tient plus.
        #expect(HomeLightsFit.visibleScenes(widths: widths, available: 450, spacing: 12, moreWidth: 96) == 3)
        #expect(HomeLightsFit.visibleScenes(widths: widths, available: 100, spacing: 12, moreWidth: 96) == 0)
    }

    /// Tuiles de 64 pt (spécification, 5.6) : la carte des lampes d'une rangée de l'accueil garde deux rangées
    /// entières sous le curseur et les scènes.
    @MainActor @Test func sixtyFourPointTilesKeepTwoRowsInAHomeRow() {
        let row = HomeGridFit.rowHeight(height: HomeGridFit.referenceSize.height, headerHeight: 96, spacing: 16)
        let padding: CGFloat = 16
        let tiles = row - padding * 2 - 12 - 44 - 12 - HomeLightsSection.controlHeight
        let grid = HomeLightsFit.tileGrid(count: 6, width: 556 - padding * 2, height: tiles,
                                          minWidth: HomeLightsSection.tileMinWidth,
                                          tileHeight: HomeLightsSection.tileHeight, spacing: HomeLightsSection.tileSpacing)
        #expect(HomeLightsSection.tileHeight == 64)
        #expect(grid.visibleRows == 2)
        #expect(grid.columns == 3)
        #expect(grid.height <= tiles)
    }
}
