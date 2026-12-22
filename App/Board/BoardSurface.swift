import SwiftUI

/// The one static shadow of a board (polish P5, C1).
///
/// Before, every board carried `.compositingGroup().shadow(...)`: each animated frame (a landing digit, a unit
/// sweep, a hint pulse, a lesson figure) flattened the whole live board and blurred it again, and in the minefield
/// mode the rail beads cast a smudge of their own. A board is an opaque rounded rectangle
/// (`Theme.boardCornerRadius`), so an opaque plate of the same shape behind it casts the same shadow, and it is
/// drawn once: the plate never changes while the board above it animates.
enum BoardSurface {
    static let shadowColor: Color = Color.black.opacity(0.10)
    static let shadowRadius: CGFloat = 16
    static let shadowX: CGFloat = 0
    static let shadowY: CGFloat = 6

    /// Where the board grid sits inside a minefield board block (`MineBoardBlock`, `MineExplainBoardBlock`): below
    /// the column rail and right of the row rail. `rails` 0 (the sudoku modes) = the whole view.
    static func railInsets(_ rails: CGFloat) -> EdgeInsets {
        let r: CGFloat = max(0, rails)
        return EdgeInsets(top: r, leading: r, bottom: 0, trailing: 0)
    }
}

/// The plate: board-coloured, the board's shape, with the board shadow. Hidden behind the opaque board itself; never
/// hit-tested and not an accessibility element.
struct BoardShadowPlate: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.boardCornerRadius, style: .continuous)
            .fill(Theme.boardBackground)
            .shadow(color: BoardSurface.shadowColor, radius: BoardSurface.shadowRadius, x: BoardSurface.shadowX,
                    y: BoardSurface.shadowY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// The board shadow behind this view (C1). `insets`: the board grid's place inside the view when the view is
    /// larger than the grid (minefield rails, a lesson figure's tag line); zero = the view is the board. Layout is
    /// not changed.
    func boardShadow(insets: EdgeInsets = EdgeInsets()) -> some View {
        return self.background {
            BoardShadowPlate()
                .padding(insets)
        }
    }
}
