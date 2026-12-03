import SwiftUI
import SudokuCore

/// A straight mark from one cell's centre to another's (a hidden single's blocker → a cell it blocks).
struct FigureSegment: Equatable {
    let from: Int
    let to: Int
}

/// Overlay marks of an animated board figure (teach E4c, PLAN-e4 §9.2, D10). Built from the step's fields and its
/// evidence only (no switch over `Technique`), so later techniques animate without new code. Progress windows:
/// - `sweeps`: the step's houses, an accent band growing along each in turn (0–0.35), then fading out (the base
///   stage already bands them);
/// - `pulses`: pattern cells and blockers, an accent ring fading in (0.2–0.5);
/// - `rays`: blocker → blocked cell, drawn out (0.35–0.7);
/// - `link`: the pattern cells in order (2 = a segment, 3 = a polyline, 4 = the rectangle and both diagonals),
///   drawn out (0.35–0.7);
/// - `strikes`: the cells that lose candidates, a red ring each, one by one (0.7–1.0); only on a result figure.
/// At progress 1 the pulses, rays, link and strikes stay; the sweeps are gone.
struct FigureMarks: Equatable {
    var sweeps: [[Int]] = []
    var pulses: [Int] = []
    var rays: [FigureSegment] = []
    var link: [Int] = []
    var strikes: [Int] = []

    static let none: FigureMarks = FigureMarks()

    var isEmpty: Bool {
        return sweeps.isEmpty && pulses.isEmpty && rays.isEmpty && link.isEmpty && strikes.isEmpty
    }

    /// Marks of a trace figure. `values`: the board before the step; `showsResult`: the figure ends on the result
    /// stage (strikes are drawn only then).
    static func make(step: SolveStep, evidence: StepEvidence, values: [UInt8], showsResult: Bool) -> FigureMarks {
        var marks: FigureMarks = FigureMarks()
        for house in step.houses {
            marks.sweeps.append(house.cells)
        }
        var placed: Set<Int> = []
        for p in step.placements {
            placed.insert(p.cell)
        }
        let pattern: [Int] = step.cells.filter { (c: Int) -> Bool in c >= 0 && c < 81 && !placed.contains(c) }
        marks.pulses = pattern
        if pattern.count >= 2 && pattern.count <= 4 {
            marks.link = FigureMarks.linkOrder(pattern)
        }
        if let unit = step.houses.first, values.count == 81 {
            let unitCells: [Int] = unit.cells
            for blocker in evidence.blockers {
                let inHouse: Set<Int> = Set(blocker.house.cells)
                for from in blocker.house.cells where blocker.digits.contains(values[from]) {
                    if !marks.pulses.contains(from) {
                        marks.pulses.append(from)
                    }
                    for to in unitCells where inHouse.contains(to) && values[to] == 0 && !placed.contains(to) {
                        marks.rays.append(FigureSegment(from: from, to: to))
                    }
                }
            }
        }
        if showsResult {
            for e in step.eliminations where e.cell >= 0 && e.cell < 81 && !marks.strikes.contains(e.cell) {
                marks.strikes.append(e.cell)
            }
        }
        return marks
    }

    /// Four corners (ascending: top-left, top-right, bottom-left, bottom-right) go round the rectangle; fewer cells
    /// keep their order.
    private static func linkOrder(_ cells: [Int]) -> [Int] {
        if cells.count == 4 {
            let s: [Int] = cells.sorted()
            return [s[0], s[1], s[3], s[2]]
        }
        return cells
    }

    /// Marks of the hand-built 数独是什么 figures (PLAN-e4 §9.4): sweeps of the banded houses, pulses on the clash.
    static func handBuilt(_ name: String) -> FigureMarks {
        var marks: FigureMarks = FigureMarks()
        switch name {
        case "rules.lines":
            marks.sweeps = [House.row(4).cells, House.column(4).cells]
        case "rules.box":
            marks.sweeps = [House.box(4).cells]
        case "rules.clash":
            marks.pulses = [4 * 9 + 1, 4 * 9 + 4]
        default:
            break
        }
        return marks
    }

    // MARK: - Drawing (nonisolated, like ExplainBoardView)

    static let sweepEnd: Double = 0.35
    static let sweepFadeEnd: Double = 0.45

    nonisolated static func draw(in context: inout GraphicsContext, marks: FigureMarks, progress: Double,
                                 side: CGFloat) {
        let p: Double = min(max(progress, 0), 1)
        drawSweeps(in: &context, sweeps: marks.sweeps, progress: p, side: side)
        let ring: Double = FigureMarks.window(p, from: 0.2, to: 0.5)
        if ring > 0 {
            for c in marks.pulses {
                drawRing(in: &context, cell: c, side: side, color: Color.accentColor.opacity(ring), inset: 2)
            }
        }
        let drawn: Double = FigureMarks.window(p, from: 0.35, to: 0.7)
        if drawn > 0 {
            let lineColor: Color = Color.accentColor.opacity(0.85)
            for ray in marks.rays {
                drawSegment(in: &context, ray.from, ray.to, fraction: drawn, side: side, color: lineColor, width: 2)
            }
            drawLink(in: &context, cells: marks.link, fraction: drawn, side: side)
        }
        let count: Int = marks.strikes.count
        if count > 0 && p > 0.7 {
            let slot: Double = 0.3 / Double(count)
            for (k, c) in marks.strikes.enumerated() {
                let start: Double = 0.7 + slot * Double(k)
                let alpha: Double = FigureMarks.window(p, from: start, to: start + slot)
                if alpha > 0 {
                    drawRing(in: &context, cell: c, side: side, color: Color.red.opacity(0.8 * alpha), inset: 1.5)
                }
            }
        }
    }

    /// 0 before `from`, 1 after `to`, linear in between.
    nonisolated static func window(_ p: Double, from: Double, to: Double) -> Double {
        if p <= from { return 0 }
        if p >= to || to <= from { return 1 }
        return (p - from) / (to - from)
    }

    private nonisolated static func center(_ cell: Int, side: CGFloat) -> CGPoint {
        let c: Int = min(max(cell, 0), 80)
        return CGPoint(x: (CGFloat(c % 9) + 0.5) * side, y: (CGFloat(c / 9) + 0.5) * side)
    }

    private nonisolated static func drawSweeps(in context: inout GraphicsContext, sweeps: [[Int]], progress: Double,
                                               side: CGFloat) {
        guard !sweeps.isEmpty, progress < sweepFadeEnd else { return }
        let fade: Double = 1 - FigureMarks.window(progress, from: sweepEnd, to: sweepFadeEnd)
        let slot: Double = sweepEnd / Double(sweeps.count)
        for (k, cells) in sweeps.enumerated() where !cells.isEmpty {
            let grow: Double = FigureMarks.window(progress, from: slot * Double(k), to: slot * Double(k + 1))
            if grow <= 0 { continue }
            var minX: CGFloat = CGFloat.greatestFiniteMagnitude
            var minY: CGFloat = CGFloat.greatestFiniteMagnitude
            var maxX: CGFloat = 0
            var maxY: CGFloat = 0
            for c in cells where c >= 0 && c < 81 {
                let x: CGFloat = CGFloat(c % 9) * side
                let y: CGFloat = CGFloat(c / 9) * side
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x + side)
                maxY = max(maxY, y + side)
            }
            if maxX <= minX || maxY <= minY { continue }
            let width: CGFloat = maxX - minX
            let height: CGFloat = maxY - minY
            let rect: CGRect
            if width > height {
                rect = CGRect(x: minX, y: minY, width: width * CGFloat(grow), height: height)
            } else {
                rect = CGRect(x: minX, y: minY, width: width, height: height * CGFloat(grow))
            }
            context.fill(Path(rect), with: GraphicsContext.Shading.color(Color.accentColor.opacity(0.25 * fade)))
        }
    }

    private nonisolated static func drawRing(in context: inout GraphicsContext, cell: Int, side: CGFloat,
                                             color: Color, inset: CGFloat) {
        guard cell >= 0, cell < 81 else { return }
        let rect = CGRect(x: CGFloat(cell % 9) * side + inset, y: CGFloat(cell / 9) * side + inset,
                          width: side - 2 * inset, height: side - 2 * inset)
        let path = Path(roundedRect: rect, cornerRadius: min(6, side * 0.18))
        context.stroke(path, with: GraphicsContext.Shading.color(color), lineWidth: 2)
    }

    /// The first `fraction` of the segment from `a` to `b` (an interpolated end point; no `trimmedPath`).
    private nonisolated static func drawSegment(in context: inout GraphicsContext, _ a: Int, _ b: Int,
                                                fraction: Double, side: CGFloat, color: Color, width: CGFloat) {
        let start: CGPoint = FigureMarks.center(a, side: side)
        let end: CGPoint = FigureMarks.center(b, side: side)
        let f: CGFloat = CGFloat(min(max(fraction, 0), 1))
        let tip = CGPoint(x: start.x + (end.x - start.x) * f, y: start.y + (end.y - start.y) * f)
        var path = Path()
        path.move(to: start)
        path.addLine(to: tip)
        context.stroke(path, with: GraphicsContext.Shading.color(color), lineWidth: width)
    }

    private nonisolated static func drawLink(in context: inout GraphicsContext, cells: [Int], fraction: Double,
                                             side: CGFloat) {
        guard cells.count >= 2 else { return }
        let color: Color = Color.accentColor.opacity(0.85)
        for k in 0..<(cells.count - 1) {
            drawSegment(in: &context, cells[k], cells[k + 1], fraction: fraction, side: side, color: color, width: 2)
        }
        if cells.count == 4 {
            drawSegment(in: &context, cells[3], cells[0], fraction: fraction, side: side, color: color, width: 2)
            let thin: Color = Color.accentColor.opacity(0.5)
            drawSegment(in: &context, cells[0], cells[2], fraction: fraction, side: side, color: thin, width: 1.5)
            drawSegment(in: &context, cells[1], cells[3], fraction: fraction, side: side, color: thin, width: 1.5)
        }
    }
}

/// One frame of an animated board figure (teach E4c, PLAN-e4 §9.2): the stage of the current progress drawn by
/// `ExplainBoardView`, the next stage cross-fading in between two key frames, and one `Canvas` of overlay marks.
/// At a key frame exactly it draws that stage alone (plus the marks), so the stills of E4b stay the base layer.
struct BoardAnimationView: View {
    let stages: [ExplainScene]
    let marks: FigureMarks
    /// 0...1.
    let progress: Double
    let side: CGFloat

    /// Progress of each stage's key frame: 3 stages 0.35 / 0.70 / 1.0 (where, why, result); 2 stages 0.5 / 1.0;
    /// 1 stage 1.0.
    static func keyFrames(_ count: Int) -> [Double] {
        if count <= 1 { return [1.0] }
        if count == 3 { return [0.35, 0.70, 1.0] }
        var frames: [Double] = []
        for k in 0..<count {
            frames.append(Double(k + 1) / Double(count))
        }
        return frames
    }

    /// The stage shown below and the stage fading in above it with its opacity (nil at or after the last key frame).
    static func layers(count: Int, progress: Double) -> (base: Int, next: Int?, opacity: Double) {
        let frames: [Double] = BoardAnimationView.keyFrames(count)
        let last: Int = max(0, count - 1)
        if count <= 1 || progress >= frames[last] {
            return (base: last, next: nil, opacity: 0)
        }
        var base: Int = 0
        for k in 0..<frames.count where frames[k] <= progress {
            base = k
        }
        if progress < frames[0] {
            return (base: 0, next: nil, opacity: 0)
        }
        let span: Double = frames[base + 1] - frames[base]
        let f: Double = span > 0 ? (progress - frames[base]) / span : 1
        return (base: base, next: base + 1, opacity: min(max(f, 0), 1))
    }

    var body: some View {
        let cell: CGFloat = floor(side / 9 * 2) / 2
        let total: CGFloat = cell * 9
        let shown: (base: Int, next: Int?, opacity: Double) = BoardAnimationView.layers(count: stages.count,
                                                                                         progress: progress)
        let drawnMarks: FigureMarks = marks
        let p: Double = progress
        ZStack(alignment: .topLeading) {
            stageView(shown.base)
            if let next = shown.next, shown.opacity > 0 {
                stageView(next)
                    .opacity(shown.opacity)
            }
            if !drawnMarks.isEmpty {
                Canvas { context, _ in
                    FigureMarks.draw(in: &context, marks: drawnMarks, progress: p, side: cell)
                }
                .frame(width: total, height: total)
                .allowsHitTesting(false)
            }
        }
        .frame(width: total, height: total)
    }

    @ViewBuilder
    private func stageView(_ index: Int) -> some View {
        if index >= 0 && index < stages.count {
            ExplainBoardView(scene: stages[index], cages: [], cageOf: [], isKiller: false, boardSide: side)
        }
    }
}
