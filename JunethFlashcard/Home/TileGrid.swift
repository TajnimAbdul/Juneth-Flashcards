import SwiftUI

/// Where each tile goes in a grid of equal columns, filled a row at a time, and what a tile dragged over it would do.
nonisolated struct TileGrid: Equatable {
    static let columns = 3
    static let spacing = Spacing.lg
    /// As tall as a deck's card and the painting around it.
    static let tileHeight: CGFloat = 160 + 2 * Spacing.lg
    /// The share of a folder, at either side, where a deck goes beside it instead of into it.
    private static let folderEdge: CGFloat = 0.18

    var width: CGFloat

    enum Move: Equatable {
        case into(Folder.ID)
        case arrange([UUID])
    }

    private var tileWidth: CGFloat {
        max(0, (width - Self.spacing * CGFloat(Self.columns - 1)) / CGFloat(Self.columns))
    }

    func height(for count: Int) -> CGFloat {
        let rows = CGFloat((count + Self.columns - 1) / Self.columns)
        return max(0, rows * (Self.tileHeight + Self.spacing) - Self.spacing)
    }

    func frame(at index: Int) -> CGRect {
        CGRect(
            x: CGFloat(index % Self.columns) * (tileWidth + Self.spacing),
            y: CGFloat(index / Self.columns) * (Self.tileHeight + Self.spacing),
            width: tileWidth,
            height: Self.tileHeight
        )
    }

    /// The tile at a point. Past the last tile counts as the last one. `nil` between tiles and outside the grid.
    func index(at point: CGPoint, count: Int) -> Int? {
        guard count > 0, point.y >= 0, (0..<max(width, 1)).contains(point.x) else { return nil }
        let column = min(Self.columns - 1, Int(point.x / (tileWidth + Self.spacing)))
        let index = Int(point.y / (Self.tileHeight + Self.spacing)) * Self.columns + column
        guard index < count else { return count - 1 }
        return frame(at: index).contains(point) ? index : nil
    }

    /// What dropping a tile here would do. `nil` if there's nothing here to change.
    ///
    /// - Parameter folders: Folders that take the tile. None if it's a folder itself.
    func move(_ id: UUID, to point: CGPoint, in order: [UUID], folders: Set<Folder.ID>) -> Move? {
        guard let index = index(at: point, count: order.count), order[index] != id else { return nil }
        let target = order[index]
        var others = order.filter { $0 != id }
        var place = index
        if folders.contains(target), frame(at: index).contains(point) {
            let across = (point.x - frame(at: index).minX) / tileWidth
            if (Self.folderEdge...(1 - Self.folderEdge)).contains(across) { return .into(target) }
            place = (others.firstIndex(of: target) ?? 0) + (across < 0.5 ? 0 : 1)
        }
        others.insert(id, at: min(place, others.count))
        return .arrange(others)
    }
}

/// Lays tiles out on a `TileGrid`. They keep their identity from one row to another, so they slide to a new place.
struct TileLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let grid = TileGrid(width: proposal.replacingUnspecifiedDimensions().width)
        return CGSize(width: grid.width, height: grid.height(for: subviews.count))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let grid = TileGrid(width: bounds.width)
        for (index, subview) in subviews.enumerated() {
            let frame = grid.frame(at: index)
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }
}
