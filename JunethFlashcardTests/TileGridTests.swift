import Foundation
import Testing
@testable import JunethFlashcard

struct TileGridTests {
    private let grid = TileGrid(width: 1152)
    private let ids = (0..<5).map { _ in UUID() }

    private func point(_ index: Int, across: CGFloat = 0.5) -> CGPoint {
        let frame = grid.frame(at: index)
        return CGPoint(x: frame.minX + frame.width * across, y: frame.midY)
    }

    @Test func fillsARowAtATime() {
        #expect(grid.frame(at: 0).origin == .zero)
        #expect(grid.frame(at: 2).maxX == 1152)
        #expect(grid.frame(at: 3).minX == 0)
        #expect(grid.frame(at: 3).minY == TileGrid.tileHeight + TileGrid.spacing)
        #expect(grid.height(for: 0) == 0)
        #expect(grid.height(for: 4) == grid.frame(at: 3).maxY)
    }

    @Test func findsTheTileUnderAPoint() {
        for index in ids.indices { #expect(grid.index(at: point(index), count: 5) == index) }
        // The empty cell after the last tile, below the grid, between two tiles, and above it.
        #expect(grid.index(at: point(5), count: 5) == 4)
        #expect(grid.index(at: point(9), count: 5) == 4)
        #expect(grid.index(at: CGPoint(x: grid.frame(at: 0).maxX + 5, y: 50), count: 5) == nil)
        #expect(grid.index(at: CGPoint(x: 50, y: -5), count: 5) == nil)
    }

    @Test func takesThePlaceOfTheTileItIsHeldOver() {
        #expect(grid.move(ids[0], to: point(2), in: ids, folders: []) == .arrange([ids[1], ids[2], ids[0], ids[3], ids[4]]))
        #expect(grid.move(ids[4], to: point(1), in: ids, folders: []) == .arrange([ids[0], ids[4], ids[1], ids[2], ids[3]]))
        #expect(grid.move(ids[3], to: point(3), in: ids, folders: []) == nil)
    }

    @Test func goesInAFolderOrBesideIt() {
        let folder = ids[2]
        #expect(grid.move(ids[0], to: point(2), in: ids, folders: [folder]) == .into(folder))
        #expect(grid.move(ids[0], to: point(2, across: 0.05), in: ids, folders: [folder]) == .arrange([ids[1], ids[0], folder, ids[3], ids[4]]))
        #expect(grid.move(ids[0], to: point(2, across: 0.95), in: ids, folders: [folder]) == .arrange([ids[1], folder, ids[0], ids[3], ids[4]]))
    }

    @Test func theEmptySpaceAfterAFolderIsNotInIt() {
        #expect(grid.move(ids[0], to: point(5), in: ids, folders: [ids[4]]) == .arrange([ids[1], ids[2], ids[3], ids[4], ids[0]]))
    }
}
