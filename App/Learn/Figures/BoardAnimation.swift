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
///   The struck candidates themselves appear in the same order, each in its cell's slot (review fix 2);
/// - `places`: groups of cells whose digit scales in (0.6 → 1) and fades in, group by group, in the same window
///   (a single's placed digit; 数独是什么 card 1: the missing digits row by row).
/// The reveal window starts at the last but one key frame (0.70 for three stages, 0.5 for two) or at 0.7 for a
/// one-stage figure, and ends at 1. At progress 1 the pulses, rays, link and strikes stay; the sweeps are gone; the
/// board is the last stage itself (the E4b still).
struct FigureMarks: Equatable {
    var sweeps: [[Int]] = []
    var pulses: [Int] = []
    var rays: [FigureSegment] = []
    var link: [Int] = []
    var strikes: [Int] = []
    var places: [[Int]] = []

    static let none: FigureMarks = FigureMarks()

    var isEmpty: Bool {
        return !hasOverlay && places.isEmpty
    }

    /// Marks drawn by the overlay at every progress (everything except the placed digits, which the overlay draws
    /// only while they scale in).
    var hasOverlay: Bool {
        return !(sweeps.isEmpty && pulses.isEmpty && rays.isEmpty && link.isEmpty && strikes.isEmpty)
    }

    /// The figure reveals its result over time (struck candidates or placed digits).
    var reveals: Bool {
        return !strikes.isEmpty || !places.isEmpty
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
            for p in step.placements where p.cell >= 0 && p.cell < 81 {
                marks.places.append([p.cell])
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
        case "rules.grid":
            marks.places = FigureMarks.rulesGridRows()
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

    /// 数独是什么 card 1: the cells the solution fills, one group per row (the digits pop in row by row).
    private static func rulesGridRows() -> [[Int]] {
        guard let puzzle = LessonPuzzles.puzzle(for: Technique.nakedSingle), puzzle.givens.count == 81 else {
            return []
        }
        var rows: [[Int]] = []
        for r in 0..<9 {
            var cells: [Int] = []
            for c in 0..<9 where puzzle.givens[r * 9 + c] == 0 {
                cells.append(r * 9 + c)
            }
            if !cells.isEmpty {
                rows.append(cells)
            }
        }
        return rows
    }

    // MARK: - Drawing (nonisolated, like ExplainBoardView)

    static let sweepEnd: Double = 0.35
    static let sweepFadeEnd: Double = 0.45

    /// Start of the window of the strike `k` of `count` (and of the place group `k` of `count`) in `from...1`.
    nonisolated static func slotStart(_ k: Int, count: Int, from: Double) -> Double {
        let slot: Double = (1 - from) / Double(max(count, 1))
        return from + slot * Double(k)
    }

    nonisolated static func slotLength(count: Int, from: Double) -> Double {
        return (1 - from) / Double(max(count, 1))
    }

    /// `revealFrom`: start of the reveal window (`BoardAnimationView.revealFrom`).
    nonisolated static func draw(in context: inout GraphicsContext, marks: FigureMarks, progress: Double,
                                 revealFrom: Double, side: CGFloat) {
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
        if count > 0 && p > revealFrom {
            let slot: Double = FigureMarks.slotLength(count: count, from: revealFrom)
            for (k, c) in marks.strikes.enumerated() {
                let start: Double = FigureMarks.slotStart(k, count: count, from: revealFrom)
                let alpha: Double = FigureMarks.window(p, from: start, to: start + slot)
                if alpha > 0 {
                    drawRing(in: &context, cell: c, side: side, color: Color.red.opacity(0.8 * alpha), inset: 1.5)
                }
            }
        }
    }

    /// The digits of the place groups that are scaling in at `progress` (size 0.6 → 1, fading in), drawn like
    /// `ExplainBoardView` draws them in `scene` (the last stage). A group before its slot is not drawn (the board
    /// shows the cell as it was); after its slot the board draws the digit itself.
    nonisolated static func drawPlaces(in context: inout GraphicsContext, groups: [[Int]], scene: ExplainScene,
                                       progress: Double, revealFrom: Double, side: CGFloat) {
        guard !groups.isEmpty, progress < 1, scene.cells.count >= 81 else { return }
        let count: Int = groups.count
        let slot: Double = FigureMarks.slotLength(count: count, from: revealFrom)
        for (k, cells) in groups.enumerated() {
            let start: Double = FigureMarks.slotStart(k, count: count, from: revealFrom)
            let f: Double = FigureMarks.window(progress, from: start, to: start + slot)
            if f <= 0 || f >= 1 { continue }
            for c in cells where c >= 0 && c < 81 {
                let cell: ExplainCell = scene.cells[c]
                let placed: Bool = cell.placing != 0
                let digit: UInt8 = placed ? cell.placing : cell.value
                if digit == 0 { continue }
                let weight: Font.Weight = placed ? Font.Weight.bold
                    : (cell.isGiven ? Font.Weight.semibold : Font.Weight.medium)
                let color: Color = (cell.isGiven && !placed) ? Color.primary : Color.accentColor
                let size: CGFloat = side * 0.56 * CGFloat(0.6 + 0.4 * f)
                let label: Text = Text(verbatim: String(digit))
                    .font(.system(size: max(1, size), weight: weight, design: .rounded))
                    .foregroundStyle(color.opacity(f))
                let resolved: GraphicsContext.ResolvedText = context.resolve(label)
                context.draw(resolved, at: FigureMarks.center(c, side: side), anchor: UnitPoint.center)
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

    /// Start of the reveal window (strikes, placed digits): the last but one key frame (three stages 0.70, two 0.5),
    /// or 0.7 for a one-stage figure (PLAN-e4 §9.2).
    static func revealFrom(_ count: Int) -> Double {
        let frames: [Double] = BoardAnimationView.keyFrames(count)
        if frames.count >= 2 {
            return frames[frames.count - 2]
        }
        return 0.7
    }

    /// The board is the revealed last stage (instead of the stage cross-fade): a figure that reveals its result,
    /// before progress 1, inside the reveal window (a one-stage figure: at any progress below 1). Never at a key
    /// frame of the frozen path, so the stills stay E4b's stages.
    static func isRevealing(count: Int, marks: FigureMarks, progress: Double) -> Bool {
        guard marks.reveals, count >= 1, progress < 1 else { return false }
        if count == 1 {
            return true
        }
        return progress > BoardAnimationView.revealFrom(count)
    }

    /// The last stage with only the part of its result reached at `progress` (review fix 2): the struck candidates
    /// of each strike cell appear one by one in that cell's slot; a place group shows its cells as in `before` (the
    /// stage before, or empty) until its slot starts, empty while the overlay scales the digit in, and as in `last`
    /// once its slot ends. At progress 1 this is `last` itself.
    static func revealed(_ last: ExplainScene, before: ExplainScene?, marks: FigureMarks, progress: Double,
                         from: Double) -> ExplainScene {
        var scene: ExplainScene = last
        let strikeCount: Int = marks.strikes.count
        let strikeSlot: Double = FigureMarks.slotLength(count: strikeCount, from: from)
        for (k, c) in marks.strikes.enumerated() where c >= 0 && c < scene.cells.count {
            let struck: UInt16 = last.cells[c].struck
            if struck == 0 { continue }
            var bits: [UInt16] = []
            for d in 0..<9 {
                let bit: UInt16 = UInt16(1) << UInt16(d)
                if struck & bit != 0 {
                    bits.append(bit)
                }
            }
            let start: Double = FigureMarks.slotStart(k, count: strikeCount, from: from)
            var shown: UInt16 = 0
            for (j, bit) in bits.enumerated() {
                let at: Double = start + strikeSlot * Double(j + 1) / Double(bits.count + 1)
                if progress >= at {
                    shown |= bit
                }
            }
            scene.cells[c].struck = shown
        }
        let groupCount: Int = marks.places.count
        let groupSlot: Double = FigureMarks.slotLength(count: groupCount, from: from)
        for (k, cells) in marks.places.enumerated() {
            let start: Double = FigureMarks.slotStart(k, count: groupCount, from: from)
            let f: Double = FigureMarks.window(progress, from: start, to: start + groupSlot)
            if f >= 1 { continue }
            for c in cells where c >= 0 && c < scene.cells.count {
                if f <= 0, let earlier = before, c < earlier.cells.count {
                    scene.cells[c] = earlier.cells[c]
                } else {
                    var cell: ExplainCell = scene.cells[c]
                    cell.value = 0
                    cell.placing = 0
                    cell.candidates = 0
                    cell.kept = 0
                    cell.struck = 0
                    cell.wrongDigit = 0
                    scene.cells[c] = cell
                }
            }
        }
        return scene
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
        let from: Double = BoardAnimationView.revealFrom(stages.count)
        let revealing: Bool = BoardAnimationView.isRevealing(count: stages.count, marks: marks, progress: progress)
        let lastScene: ExplainScene = stages.last ?? ExplainScene(cells: [], outlined: [], spoken: [])
        ZStack(alignment: .topLeading) {
            if revealing {
                revealedView(progress: p, from: from)
            } else {
                stageView(shown.base)
                if let next = shown.next, shown.opacity > 0 {
                    stageView(next)
                        .opacity(shown.opacity)
                }
            }
            if drawnMarks.hasOverlay || (revealing && !drawnMarks.places.isEmpty) {
                Canvas { context, _ in
                    FigureMarks.draw(in: &context, marks: drawnMarks, progress: p, revealFrom: from, side: cell)
                    FigureMarks.drawPlaces(in: &context, groups: drawnMarks.places, scene: lastScene, progress: p,
                                           revealFrom: from, side: cell)
                }
                .frame(width: total, height: total)
                .allowsHitTesting(false)
            }
        }
        .frame(width: total, height: total)
    }

    /// The last stage with the result revealed up to `progress` (time path only).
    @ViewBuilder
    private func revealedView(progress: Double, from: Double) -> some View {
        if let last = stages.last {
            let before: ExplainScene? = stages.count >= 2 ? stages[stages.count - 2] : nil
            let scene: ExplainScene = BoardAnimationView.revealed(last, before: before, marks: marks,
                                                                  progress: progress, from: from)
            ExplainBoardView(scene: scene, cages: [], cageOf: [], isKiller: false, boardSide: side)
        }
    }

    @ViewBuilder
    private func stageView(_ index: Int) -> some View {
        if index >= 0 && index < stages.count {
            ExplainBoardView(scene: stages[index], cages: [], cageOf: [], isKiller: false, boardSide: side)
        }
    }
}
