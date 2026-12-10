import Testing
@testable import RaymarchCore

@Suite struct PanelGridTests {
    @Test func sizesCellsToFillTheWidth() {
        let grid = PanelGrid(width: 311, height: 130, cellSize: 60)
        #expect(grid.columns == 5)
        #expect(grid.rows == 2)
        #expect(grid.cellWidth * Double(grid.columns) == 311)
        #expect(grid.capacity == 10)
        #expect(PanelGrid(width: 239, height: 130, cellSize: 60).columns == 3)
        #expect(PanelGrid(width: 311, height: 130, cellSize: 80).columns == 3)
        #expect(PanelGrid(width: 40, height: 50, cellSize: 60).capacity == 1)
    }

    @Test func movesInTwoDimensionsAndHandlesPartialRows() {
        let grid = PanelGrid(width: 300, height: 130, cellSize: 60)
        #expect(grid.move(from: 3, toward: .right, count: 13) == 4)
        #expect(grid.move(from: 4, toward: .right, count: 13) == 4)
        #expect(grid.move(from: 5, toward: .left, count: 13) == 5)
        #expect(grid.move(from: 3, toward: .down, count: 13) == 8)
        #expect(grid.move(from: 8, toward: .down, count: 13) == 12)
        #expect(grid.move(from: 12, toward: .up, count: 13) == 7)
        #expect(grid.move(from: 12, toward: .down, count: 13) == 12)
        #expect(grid.move(from: 3, toward: .up, count: 13) == 3)
    }

    @Test func scrollsAndRevealsCompleteRows() {
        let grid = PanelGrid(width: 300, height: 130, cellSize: 60)
        #expect(grid.reveal(14, offset: 0, count: 23) == 5)
        #expect(grid.reveal(2, offset: 10, count: 23) == 0)
        #expect(grid.reveal(22, offset: 15, count: 23) == 15)
        #expect(grid.scroll(from: 0, by: grid.rows, count: 23) == 10)
        #expect(grid.scroll(from: 10, by: grid.rows, count: 23) == 15)
        #expect(grid.scroll(from: 5, by: -grid.rows, count: 23) == 0)
        #expect(grid.reveal(0, offset: 10, count: 0) == 0)
    }
}
