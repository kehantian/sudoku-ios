import SwiftUI
import SudokuCore

/// One unit sweep (improvement plan A1-2): the cells of the row, column or box (or several at once) that a placed
/// digit left with nine different digits, each with its place in the wave. Set by `GameModel.input`, drawn by
/// `UnitSweepLayer` from `start`, so rebuilding the board (a rotation) continues the wave and never replays it.
struct UnitSweep: Equatable, Sendable {
    /// +1 per sweep within a game model (`GameModel.unitSweepSerial`).
    let serial: Int
    /// The cells to tint, ascending, each once.
    let cells: [Int]
    /// Place of each cell in the wave (0...8), parallel to `cells`: its position in its unit (a row runs left to
    /// right, a column top to bottom, a box in reading order); a cell of two finished units takes the earlier place.
    let steps: [Int]
    /// When the digit was placed (t = 0 of the wave).
    let start: Date

    /// The sweep of `units` (indices into `Board.units`, as `GameState.completedUnits` returns them).
    static func make(serial: Int, units: [Int], start: Date) -> UnitSweep {
        var place = [Int](repeating: -1, count: 81)
        for u in units where u >= 0 && u < Board.units.count {
            let unit: [Int] = Board.units[u]
            for k in 0..<unit.count {
                let cell: Int = unit[k]
                if place[cell] < 0 || k < place[cell] {
                    place[cell] = k
                }
            }
        }
        var cells: [Int] = []
        var steps: [Int] = []
        for cell in 0..<81 where place[cell] >= 0 {
            cells.append(cell)
            steps.append(place[cell])
        }
        return UnitSweep(serial: serial, cells: cells, steps: steps, start: start)
    }
}

/// How the sweep is shown. The rule of `BoardMotion`, with Reduce Motion kept apart from UI tests: UI tests without
/// `-uitest-motion 1` build no layer at all (screenshots unchanged); Reduce Motion fades the whole unit once, with no
/// travel; otherwise the wave travels.
enum UnitSweepMode: Equatable {
    case off
    case fade
    case travel

    static func make(reduceMotion: Bool, config: UITestConfig) -> UnitSweepMode {
        if config.isUITest && !config.motion {
            return UnitSweepMode.off
        }
        return reduceMotion ? UnitSweepMode.fade : UnitSweepMode.travel
    }
}

/// Timing of the sweep (plan A1-2: about 0.45 s, 25 ms stagger).
enum UnitSweepMotion {
    /// Delay between neighbouring cells of the wave.
    static let stagger: Double = 0.025
    /// Rise and fall of one cell's tint.
    static let cellDuration: Double = 0.25
    /// The whole sweep: the last of nine cells ends at 8 × 25 ms + 0.25 s = 0.45 s.
    static let total: Double = 8 * stagger + cellDuration
    /// Opacity of the accent tint at a cell's peak.
    static let peak: Double = 0.30

    /// Opacity of the accent tint of the cell at place `step`, `elapsed` seconds after the placement: one smooth
    /// rise and fall, 0 before the cell's turn and after it. `uniform` (Reduce Motion): every cell follows the same
    /// single fade over the whole duration.
    static func level(elapsed: Double, step: Int, uniform: Bool) -> Double {
        let delay: Double = uniform ? 0 : Double(max(0, step)) * stagger
        let length: Double = uniform ? total : cellDuration
        let p: Double = (elapsed - delay) / length
        if p <= 0 || p >= 1 {
            return 0
        }
        return peak * sin(Double.pi * p)
    }

    /// Seconds until the sweep that began at `start` has ended (0 or less: it is over).
    static func remaining(start: Date, now: Date) -> Double {
        return total - now.timeIntervalSince(start)
    }
}

/// The sweep's tint, drawn above the board's overlay inside its clip (beside `HintFlashLayer`): one `Canvas` in a
/// 60 Hz `TimelineView` (the `ConfettiLayer` spelling), every cell from the closed form `UnitSweepMotion.level`, plain
/// values only. Translucent, never hit-tested, hidden from VoiceOver. `GameContent` removes the layer when the sweep
/// has ended, so the timeline does not keep ticking.
struct UnitSweepLayer: View {
    let sweep: UnitSweep
    /// Reduce Motion: one uniform fade, no travel.
    let uniform: Bool

    var body: some View {
        let cells: [Int] = sweep.cells
        let steps: [Int] = sweep.steps
        let origin: Date = sweep.start
        let flat: Bool = uniform
        TimelineView(.periodic(from: origin, by: 1.0 / 60.0)) { context in
            Canvas { gc, size in
                UnitSweepLayer.draw(in: &gc, size: size, time: context.date.timeIntervalSince(origin), cells: cells,
                                    steps: steps, uniform: flat)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    nonisolated static func draw(in context: inout GraphicsContext, size: CGSize, time: Double, cells: [Int],
                                 steps: [Int], uniform: Bool) {
        let side: CGFloat = size.width / 9
        for k in 0..<min(cells.count, steps.count) {
            let level: Double = UnitSweepMotion.level(elapsed: time, step: steps[k], uniform: uniform)
            if level <= 0 { continue }
            let cell: Int = cells[k]
            let rect: CGRect = CGRect(x: CGFloat(cell % 9) * side, y: CGFloat(cell / 9) * side, width: side,
                                      height: side)
            context.fill(Path(rect), with: GraphicsContext.Shading.color(Color.accentColor.opacity(level)))
        }
    }
}
