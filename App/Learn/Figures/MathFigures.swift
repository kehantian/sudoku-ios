import SwiftUI
import SudokuCore

/// A drawn figure of the 数学 group (teach E5, PLAN-e4 §10.2): a `LessonCardKind.figure(name)` card, or a board
/// name that is not a 9 x 9 board ("count.swap4"). `occurrence` counts the earlier cards of the lesson with the same
/// name (0 = first): a repeated name draws its later state (latin.officers 2nd: the clash in red; killer.chips 2nd:
/// the four edge sums). Played by `FigurePlayer` (time path and frozen path, two key frames).
struct DrawnFigure: Equatable {
    let name: String
    let occurrence: Int

    /// Board names drawn here instead of by `BoardAnimationView`.
    static func isDrawnBoard(_ name: String) -> Bool {
        return name == "count.swap4"
    }

    /// Key frames: the build-up half way, then the final picture.
    var keyFrames: [Double] {
        return [0.5, 1.0]
    }

    /// VoiceOver label (COPY-E5-E6-FINAL §4.2); the 4 x 4 swap board speaks its caption.
    var label: String {
        if let summary = S.figureSummary(name) {
            return summary
        }
        if DrawnFigure.isDrawnBoard(name) {
            return S.figureCaptionSmall
        }
        return S.lessonFigure
    }
}

/// One frame of a drawn figure: a board-coloured square and one `Canvas`.
struct DrawnFigureView: View {
    let figure: DrawnFigure
    let progress: Double
    let side: CGFloat

    var body: some View {
        let name: String = figure.name
        let occurrence: Int = figure.occurrence
        let p: Double = progress
        let caption: String = S.figureCaptionSmall
        ZStack {
            RoundedRectangle(cornerRadius: Theme.boardCornerRadius, style: .continuous)
                .fill(Theme.boardBackground)
            Canvas { context, size in
                MathFigures.draw(in: &context, name: name, occurrence: occurrence, progress: p, size: size,
                                 caption: caption)
            }
        }
        .frame(width: side, height: side)
    }
}

/// The drawings (nonisolated, like `ExplainBoardView`). Every number comes from `LessonMath` (Core); no words are
/// drawn except the localised caption of the 4 x 4 board.
enum MathFigures {

    nonisolated static func draw(in context: inout GraphicsContext, name: String, occurrence: Int, progress: Double,
                                 size: CGSize, caption: String) {
        let s: CGFloat = min(size.width, size.height)
        let p: Double = min(max(progress, 0), 1)
        guard s > 1 else { return }
        switch name {
        case "latin.square":
            latinSquare(in: &context, s: s, p: p)
        case "latin.officers":
            officers(in: &context, s: s, p: p, clash: occurrence > 0)
        case "latin.pair3":
            pair3(in: &context, s: s, p: p)
        case "count.roll":
            roll(in: &context, s: s, p: p, text: LessonMath.filledGridsText, people: false)
        case "count.ess":
            roll(in: &context, s: s, p: p, text: LessonMath.grouped(LessonMath.essentiallyDifferent), people: true)
        case "count.scale":
            scale(in: &context, s: s, p: p)
        case "count.swap4":
            swap4(in: &context, s: s, p: p, caption: caption)
        case "killer.chips":
            chips(in: &context, s: s, p: p, edges: occurrence > 0)
        case "killer.mirror":
            mirror(in: &context, s: s, p: p)
        case "killer.odd":
            digitBars(in: &context, s: s, p: p, squares: false)
        case "gauss.bars":
            gaussBars(in: &context, s: s, p: p)
        case "gauss.staircase":
            staircase(in: &context, s: s, p: p)
        case "gauss.squares":
            digitBars(in: &context, s: s, p: p, squares: true)
        default:
            break
        }
    }

    // MARK: - Helpers

    private nonisolated static func window(_ p: Double, _ from: Double, _ to: Double) -> Double {
        return FigureMarks.window(p, from: from, to: to)
    }

    private nonisolated static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat {
        return a + (b - a) * CGFloat(t)
    }

    private nonisolated static func text(in context: inout GraphicsContext, _ string: String, at point: CGPoint,
                                         size: CGFloat, weight: Font.Weight, color: Color,
                                         anchor: UnitPoint = UnitPoint.center) {
        let label: Text = Text(verbatim: string)
            .font(Font.system(size: max(1, size), weight: weight, design: Font.Design.rounded).monospacedDigit())
            .foregroundStyle(color)
        context.draw(context.resolve(label), at: point, anchor: anchor)
    }

    private nonisolated static func fill(in context: inout GraphicsContext, _ path: Path, _ color: Color) {
        context.fill(path, with: GraphicsContext.Shading.color(color))
    }

    private nonisolated static func stroke(in context: inout GraphicsContext, _ path: Path, _ color: Color,
                                           width: CGFloat) {
        context.stroke(path, with: GraphicsContext.Shading.color(color), lineWidth: width)
    }

    /// `n` x `n` grid lines at `origin` with cells of `cell`; thick lines every `box` cells (0 = none) and a frame.
    private nonisolated static func grid(in context: inout GraphicsContext, origin: CGPoint, n: Int, cell: CGFloat,
                                         box: Int) {
        let total: CGFloat = cell * CGFloat(n)
        var thin = Path()
        var thick = Path()
        for k in 1..<max(n, 2) {
            let at: CGFloat = CGFloat(k) * cell
            var v = Path()
            v.move(to: CGPoint(x: origin.x + at, y: origin.y))
            v.addLine(to: CGPoint(x: origin.x + at, y: origin.y + total))
            var h = Path()
            h.move(to: CGPoint(x: origin.x, y: origin.y + at))
            h.addLine(to: CGPoint(x: origin.x + total, y: origin.y + at))
            if box > 0 && k % box == 0 {
                thick.addPath(v)
                thick.addPath(h)
            } else {
                thin.addPath(v)
                thin.addPath(h)
            }
        }
        stroke(in: &context, thin, Theme.thinLine, width: 1)
        stroke(in: &context, thick, Theme.boxLine, width: 2)
        let frame = CGRect(x: origin.x, y: origin.y, width: total, height: total)
        stroke(in: &context, Path(roundedRect: frame, cornerRadius: 4), Theme.boxLine, width: 2)
    }

    private nonisolated static func cellRect(origin: CGPoint, row: Int, column: Int, cell: CGFloat) -> CGRect {
        return CGRect(x: origin.x + CGFloat(column) * cell, y: origin.y + CGFloat(row) * cell, width: cell,
                      height: cell)
    }

    /// A person: a head and a rounded body, `height` tall, centred at `center`.
    private nonisolated static func person(in context: inout GraphicsContext, at center: CGPoint, height: CGFloat,
                                           color: Color) {
        let head: CGFloat = height * 0.36
        let headRect = CGRect(x: center.x - head / 2, y: center.y - height / 2, width: head, height: head)
        fill(in: &context, Path(ellipseIn: headRect), color)
        let body = CGRect(x: center.x - height * 0.3, y: center.y - height / 2 + head * 1.1, width: height * 0.6,
                          height: height - head * 1.1)
        fill(in: &context, Path(roundedRect: body, cornerRadius: height * 0.2), color)
    }

    /// A rounded chip with `label`, centred at `center`.
    private nonisolated static func chip(in context: inout GraphicsContext, _ label: String, at center: CGPoint,
                                         size: CGFloat, alpha: Double) {
        guard alpha > 0 else { return }
        let width: CGFloat = CGFloat(label.count) * size * 0.62 + size * 0.9
        let height: CGFloat = size * 1.5
        let rect = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        fill(in: &context, Path(roundedRect: rect, cornerRadius: height / 2), Color.accentColor.opacity(0.15 * alpha))
        stroke(in: &context, Path(roundedRect: rect, cornerRadius: height / 2), Color.accentColor.opacity(alpha),
               width: 1)
        text(in: &context, label, at: center, size: size, weight: Font.Weight.semibold,
             color: Color.accentColor.opacity(alpha))
    }

    private nonisolated static func digitsLabel(_ mask: UInt16) -> String {
        return LessonMath.digits(mask).map { (d: Int) -> String in String(d) }.joined()
    }

    // MARK: - 拉丁方与 36 军官

    /// 4 x 4 Latin square (no boxes): the digits row by row, then row 1 and column 1 banded.
    private nonisolated static func latinSquare(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let n: Int = 4
        let cell: CGFloat = s * 0.18
        let origin = CGPoint(x: (s - cell * 4) / 2, y: (s - cell * 4) / 2)
        let rowBand: Double = window(p, 0.5, 0.75)
        let columnBand: Double = window(p, 0.75, 1.0)
        if rowBand > 0 {
            let rect = CGRect(x: origin.x, y: origin.y, width: cell * 4 * CGFloat(rowBand), height: cell)
            fill(in: &context, Path(rect), Color.accentColor.opacity(0.2))
        }
        if columnBand > 0 {
            let rect = CGRect(x: origin.x, y: origin.y, width: cell, height: cell * 4 * CGFloat(columnBand))
            fill(in: &context, Path(rect), Color.accentColor.opacity(0.2))
        }
        grid(in: &context, origin: origin, n: n, cell: cell, box: 0)
        let values: [UInt8] = LessonMath.latinSquare
        for r in 0..<n {
            let alpha: Double = window(p, Double(r) * 0.1, Double(r) * 0.1 + 0.12)
            if alpha <= 0 { continue }
            for c in 0..<n where r * n + c < values.count {
                let rect: CGRect = cellRect(origin: origin, row: r, column: c, cell: cell)
                text(in: &context, String(values[r * n + c]), at: CGPoint(x: rect.midX, y: rect.midY),
                     size: cell * 0.5, weight: Font.Weight.medium, color: Color.primary.opacity(alpha))
            }
        }
    }

    private nonisolated static func regimentColor(_ k: Int) -> Color {
        let palette: [Color] = [Color.orange, Color.green, Color.teal, Color.blue, Color.indigo, Color.purple]
        return palette[((k % palette.count) + palette.count) % palette.count]
    }

    /// 6 x 6 officers: colour = regiment, digit = rank. First card: they line up row by row; second card: the two
    /// cells holding the same officer turn red.
    private nonisolated static func officers(in context: inout GraphicsContext, s: CGFloat, p: Double, clash: Bool) {
        let n: Int = 6
        let cell: CGFloat = s * 0.14
        let origin = CGPoint(x: (s - cell * 6) / 2, y: (s - cell * 6) / 2)
        let ranks: [Int] = LessonMath.officerRanks
        let regiments: [Int] = LessonMath.officerRegiments
        let clashCells: [Int] = clash ? LessonMath.officerClash : []
        let red: Double = clash ? window(p, 0.4, 1.0) : 0
        grid(in: &context, origin: origin, n: n, cell: cell, box: 0)
        for i in 0..<(n * n) where i < ranks.count && i < regiments.count {
            let r: Int = i / n
            let c: Int = i % n
            var alpha: Double = clash ? 1 : window(p, Double(r) * 0.12, Double(r) * 0.12 + 0.3)
            let isClash: Bool = clashCells.contains(i)
            if clash && !isClash {
                alpha = 1 - 0.55 * red
            }
            if alpha <= 0 { continue }
            let rect: CGRect = cellRect(origin: origin, row: r, column: c, cell: cell)
            if isClash && red > 0 {
                fill(in: &context, Path(rect.insetBy(dx: 1, dy: 1)), Color.red.opacity(0.22 * red))
            }
            let radius: CGFloat = cell * 0.38
            let dot = CGRect(x: rect.midX - radius, y: rect.midY - radius, width: radius * 2, height: radius * 2)
            fill(in: &context, Path(ellipseIn: dot), regimentColor(regiments[i]).opacity(alpha))
            text(in: &context, String(ranks[i] + 1), at: CGPoint(x: rect.midX, y: rect.midY), size: cell * 0.42,
                 weight: Font.Weight.bold, color: Color.white.opacity(alpha))
            if isClash && red > 0 {
                stroke(in: &context, Path(ellipseIn: dot.insetBy(dx: -3, dy: -3)), Color.red.opacity(red), width: 3)
            }
        }
    }

    private nonisolated static func pairColor(_ k: Int) -> Color {
        let palette: [Color] = [Color.orange, Color.blue, Color.green]
        return palette[((k % palette.count) + palette.count) % palette.count]
    }

    /// 3 x 3 pair: the colour square first (tinted cells), then the shape square on top (circle, square, triangle
    /// in the cell's colour): every colour / shape pair once.
    private nonisolated static func pair3(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let n: Int = 3
        let cell: CGFloat = s * 0.24
        let origin = CGPoint(x: (s - cell * 3) / 2, y: (s - cell * 3) / 2)
        let colors: [Int] = LessonMath.pair3Colors
        let shapes: [Int] = LessonMath.pair3Shapes
        let tint: Double = window(p, 0, 0.45)
        let shapeAlpha: Double = window(p, 0.5, 0.95)
        for i in 0..<(n * n) where i < colors.count && i < shapes.count {
            let rect: CGRect = cellRect(origin: origin, row: i / n, column: i % n, cell: cell)
            if tint > 0 {
                fill(in: &context, Path(rect), pairColor(colors[i]).opacity(0.25 * tint))
            }
            if shapeAlpha > 0 {
                let half: CGFloat = cell * 0.26
                let box = CGRect(x: rect.midX - half, y: rect.midY - half, width: half * 2, height: half * 2)
                var path = Path()
                switch shapes[i] {
                case 0:
                    path = Path(ellipseIn: box)
                case 1:
                    path = Path(roundedRect: box, cornerRadius: half * 0.15)
                default:
                    path.move(to: CGPoint(x: box.midX, y: box.minY))
                    path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
                    path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
                    path.closeSubpath()
                }
                fill(in: &context, path, pairColor(colors[i]).opacity(shapeAlpha))
            }
        }
        grid(in: &context, origin: origin, n: n, cell: cell, box: 0)
    }

    // MARK: - 一共有多少种数独

    /// A rolling number: every digit spins and settles, left to right. `people`: below it, the count against the
    /// world's people (a shorter bar than the people's).
    private nonisolated static func roll(in context: inout GraphicsContext, s: CGFloat, p: Double, text value: String,
                                         people: Bool) {
        let chars: [Character] = Array(value)
        let digitCount: Int = chars.filter { (ch: Character) -> Bool in ch.isNumber }.count
        var shown: String = ""
        var k: Int = 0
        for ch in chars {
            guard let target = ch.wholeNumberValue else {
                shown.append(ch)
                continue
            }
            let settle: Double = 0.15 + 0.75 * Double(k) / Double(max(digitCount - 1, 1))
            if p >= settle {
                shown.append(String(target))
            } else {
                let spin: Int = (target + Int(p * 40) + k * 3) % 10
                shown.append(String(spin))
            }
            k += 1
        }
        let size: CGFloat = min(s * 0.11, s * 0.86 / (CGFloat(max(chars.count, 1)) * 0.62))
        let numberY: CGFloat = people ? s * 0.34 : s * 0.6
        text(in: &context, shown, at: CGPoint(x: s / 2, y: numberY), size: size, weight: Font.Weight.semibold,
             color: Color.accentColor)
        if people {
            let alpha: Double = window(p, 0.6, 1.0)
            guard alpha > 0 else { return }
            let full: CGFloat = s * 0.62
            let left: CGFloat = s * 0.24
            let ratio: CGFloat = CGFloat(Double(LessonMath.essentiallyDifferent) / 8.1e9)
            let barHeight: CGFloat = s * 0.06
            let gridBar = CGRect(x: left, y: s * 0.56, width: full * ratio * CGFloat(alpha), height: barHeight)
            fill(in: &context, Path(roundedRect: gridBar, cornerRadius: barHeight / 2), Color.accentColor)
            let peopleBar = CGRect(x: left, y: s * 0.7, width: full * CGFloat(alpha), height: barHeight)
            fill(in: &context, Path(roundedRect: peopleBar, cornerRadius: barHeight / 2), Color.secondary.opacity(0.5))
            miniGrid(in: &context, at: CGPoint(x: s * 0.15, y: gridBar.midY), side: s * 0.07)
            person(in: &context, at: CGPoint(x: s * 0.15, y: peopleBar.midY), height: s * 0.08,
                   color: Color.secondary)
        } else {
            miniGrid(in: &context, at: CGPoint(x: s / 2, y: s * 0.32), side: s * 0.3)
        }
    }

    /// A small 9 x 9 grid glyph.
    private nonisolated static func miniGrid(in context: inout GraphicsContext, at center: CGPoint, side: CGFloat) {
        let cell: CGFloat = side / 9
        grid(in: &context, origin: CGPoint(x: center.x - side / 2, y: center.y - side / 2), n: 9, cell: cell, box: 3)
    }

    /// Two rows: a person and the grids each gets; a clock and the ages of the universe.
    private nonisolated static func scale(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let perPerson: Double = LessonMath.significant(LessonMath.perPerson(population: 8.1e9), 1)
        let ages: Double = LessonMath.significant(LessonMath.universeAges, 2)
        let first: Double = window(p, 0, 0.45)
        let second: Double = window(p, 0.5, 0.95)
        let size: CGFloat = s * 0.06
        if first > 0 {
            person(in: &context, at: CGPoint(x: s * 0.16, y: s * 0.32), height: s * 0.14,
                   color: Color.accentColor.opacity(first))
            text(in: &context, "≈ " + LessonMath.grouped(Int(perPerson)), at: CGPoint(x: s * 0.27, y: s * 0.32),
                 size: size, weight: Font.Weight.semibold, color: Color.primary.opacity(first),
                 anchor: UnitPoint.leading)
        }
        if second > 0 {
            let r: CGFloat = s * 0.065
            let center = CGPoint(x: s * 0.16, y: s * 0.66)
            let face = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
            stroke(in: &context, Path(ellipseIn: face), Color.accentColor.opacity(second), width: 3)
            var hands = Path()
            hands.move(to: CGPoint(x: center.x, y: center.y - r * 0.7))
            hands.addLine(to: center)
            hands.addLine(to: CGPoint(x: center.x + r * 0.5, y: center.y))
            stroke(in: &context, hands, Color.accentColor.opacity(second), width: 2.5)
            text(in: &context, "≈ " + LessonMath.grouped(Int(ages)) + " ×", at: CGPoint(x: s * 0.27, y: s * 0.66),
                 size: size, weight: Font.Weight.semibold, color: Color.primary.opacity(second),
                 anchor: UnitPoint.leading)
            // The universe: a planet with a ring.
            let planet = CGPoint(x: s * 0.8, y: s * 0.66)
            let pr: CGFloat = s * 0.045
            fill(in: &context, Path(ellipseIn: CGRect(x: planet.x - pr, y: planet.y - pr, width: pr * 2,
                                                      height: pr * 2)), Color.indigo.opacity(second))
            let ring = CGRect(x: planet.x - pr * 1.9, y: planet.y - pr * 0.55, width: pr * 3.8, height: pr * 1.1)
            stroke(in: &context, Path(ellipseIn: ring), Color.indigo.opacity(second), width: 1.5)
        }
    }

    /// 4 x 4 sudoku: rows 1 and 2 banded, a link between them, then they swap places. Caption 「小棋盘示意」.
    private nonisolated static func swap4(in context: inout GraphicsContext, s: CGFloat, p: Double, caption: String) {
        let n: Int = 4
        let cell: CGFloat = s * 0.17
        let origin = CGPoint(x: (s - cell * 4) / 2 + s * 0.04, y: s * 0.1)
        let values: [UInt8] = LessonMath.swap4
        let rows: [Int] = LessonMath.swap4Rows
        let a: Int = rows.count == 2 ? rows[0] : 0
        let b: Int = rows.count == 2 ? rows[1] : 1
        let band: Double = window(p, 0, 0.35)
        if band > 0 {
            let top: CGFloat = origin.y + CGFloat(min(a, b)) * cell
            let rect = CGRect(x: origin.x, y: top, width: cell * 4 * CGFloat(band), height: cell * 2)
            fill(in: &context, Path(rect), Color.accentColor.opacity(0.18))
        }
        grid(in: &context, origin: origin, n: n, cell: cell, box: 2)
        let link: Double = window(p, 0.35, 0.7)
        if link > 0 {
            let ya: CGFloat = origin.y + (CGFloat(a) + 0.5) * cell
            let yb: CGFloat = origin.y + (CGFloat(b) + 0.5) * cell
            let x: CGFloat = origin.x - 6
            var path = Path()
            path.move(to: CGPoint(x: x, y: ya))
            path.addQuadCurve(to: CGPoint(x: x, y: yb), control: CGPoint(x: x - cell * 0.9, y: (ya + yb) / 2))
            stroke(in: &context, path, Color.accentColor.opacity(link), width: 2)
            for (y, dir) in [(ya, CGFloat(-1)), (yb, CGFloat(1))] {
                var head = Path()
                head.move(to: CGPoint(x: x - 8, y: y + dir * 6))
                head.addLine(to: CGPoint(x: x, y: y))
                head.addLine(to: CGPoint(x: x - 9, y: y - dir * 3))
                stroke(in: &context, head, Color.accentColor.opacity(link), width: 2)
            }
        }
        let move: Double = window(p, 0.7, 1.0)
        for r in 0..<n {
            var y: CGFloat = origin.y + (CGFloat(r) + 0.5) * cell
            var moving: Bool = false
            if r == a {
                y = lerp(y, origin.y + (CGFloat(b) + 0.5) * cell, move)
                moving = true
            } else if r == b {
                y = lerp(y, origin.y + (CGFloat(a) + 0.5) * cell, move)
                moving = true
            }
            for c in 0..<n where r * n + c < values.count {
                let x: CGFloat = origin.x + (CGFloat(c) + 0.5) * cell
                text(in: &context, String(values[r * n + c]), at: CGPoint(x: x, y: y), size: cell * 0.5,
                     weight: Font.Weight.medium, color: moving ? Color.accentColor : Color.primary)
            }
        }
        text(in: &context, caption, at: CGPoint(x: s / 2, y: origin.y + cell * 4 + s * 0.08), size: s * 0.045,
             weight: Font.Weight.regular, color: Color.secondary)
    }

    // MARK: - 杀手数独里的数

    /// Two histograms (2 cells, 3 cells): one bar per reachable sum, its height the number of combinations
    /// (`CageCombinations.table`). First card: the smallest and largest sum lit with their one combination; second
    /// card: the four edge sums with exactly one combination.
    private nonisolated static func chips(in context: inout GraphicsContext, s: CGFloat, p: Double, edges: Bool) {
        let grow: Double = window(p, 0, 0.5)
        let chipAlpha: Double = window(p, 0.55, 1.0)
        for (band, cells) in [2, 3].enumerated() {
            let counts: [LessonSumCount] = LessonMath.sumCounts(cells: cells)
            guard !counts.isEmpty else { continue }
            let maxCount: Int = counts.map { (c: LessonSumCount) -> Int in c.count }.max() ?? 1
            let lit: [Int]
            if edges {
                lit = LessonMath.uniqueSums(cells: cells)
            } else {
                lit = [counts[0].sum, counts[counts.count - 1].sum]
            }
            let top: CGFloat = s * (0.05 + 0.47 * CGFloat(band))
            let base: CGFloat = top + s * 0.37
            let left: CGFloat = s * 0.12
            let width: CGFloat = s * 0.84 / CGFloat(counts.count)
            let height: CGFloat = s * 0.17
            // The cage: `cells` small squares in a dashed outline.
            let box: CGFloat = s * 0.03
            for k in 0..<cells {
                let r = CGRect(x: s * 0.025, y: top + CGFloat(k) * box * 1.1, width: box, height: box)
                stroke(in: &context, Path(r), Color.secondary, width: 1)
            }
            let outline = CGRect(x: s * 0.018, y: top - box * 0.25, width: box * 1.5,
                                 height: CGFloat(cells) * box * 1.1 + box * 0.4)
            context.stroke(Path(roundedRect: outline, cornerRadius: 3),
                           with: GraphicsContext.Shading.color(Color.accentColor),
                           style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            var litIndex: Int = 0
            for (i, entry) in counts.enumerated() {
                let isLit: Bool = lit.contains(entry.sum)
                let barHeight: CGFloat = height * CGFloat(entry.count) / CGFloat(maxCount) * CGFloat(grow)
                let x: CGFloat = left + CGFloat(i) * width
                let bar = CGRect(x: x + width * 0.15, y: base - barHeight, width: width * 0.7, height: barHeight)
                let color: Color = isLit && grow >= 1 ? Color.accentColor : Color.secondary.opacity(0.35)
                if barHeight > 0 {
                    fill(in: &context, Path(roundedRect: bar, cornerRadius: 2), color)
                }
                let labelSize: CGFloat = min(width * 0.5, s * 0.03)
                text(in: &context, String(entry.sum), at: CGPoint(x: x + width / 2, y: base + labelSize * 0.9),
                     size: labelSize, weight: isLit ? Font.Weight.bold : Font.Weight.regular,
                     color: isLit ? Color.accentColor : Color.secondary)
                if isLit {
                    let masks: [UInt16] = LessonMath.combinations(cells: cells, sum: entry.sum)
                    if let mask = masks.first {
                        let chipSize: CGFloat = s * 0.032
                        let row: CGFloat = CGFloat(litIndex % 2)
                        let y: CGFloat = base - height * CGFloat(entry.count) / CGFloat(maxCount) - chipSize * 1.2
                            - row * chipSize * 1.8
                        chip(in: &context, digitsLabel(mask), at: CGPoint(x: x + width / 2, y: y), size: chipSize,
                             alpha: chipAlpha)
                    }
                    litIndex += 1
                }
            }
        }
    }

    /// Digits 1–9 over 9–1, each joined to 10 minus it; then 1+3=4 becomes 9+7=16.
    private nonisolated static func mirror(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let digitsAlpha: Double = window(p, 0, 0.25)
        let lines: Double = window(p, 0.25, 0.6)
        let chipsAlpha: Double = window(p, 0.6, 1.0)
        let topY: CGFloat = s * 0.2
        let bottomY: CGFloat = s * 0.5
        let size: CGFloat = s * 0.06
        for i in 0..<9 {
            let d: Int = i + 1
            let x: CGFloat = s * 0.1 + CGFloat(i) * s * 0.1
            let topLit: Bool = d == 1 || d == 3
            let bottomLit: Bool = d == 1 || d == 3
            if lines > 0 {
                var path = Path()
                path.move(to: CGPoint(x: x, y: topY + size * 0.8))
                path.addLine(to: CGPoint(x: x, y: lerp(topY + size * 0.8, bottomY - size * 0.8, lines)))
                stroke(in: &context, path, (topLit ? Color.accentColor : Color.secondary).opacity(0.7), width: 1.5)
            }
            text(in: &context, String(d), at: CGPoint(x: x, y: topY), size: size,
                 weight: topLit ? Font.Weight.bold : Font.Weight.medium,
                 color: (topLit ? Color.accentColor : Color.primary).opacity(digitsAlpha))
            if lines > 0 {
                text(in: &context, String(10 - d), at: CGPoint(x: x, y: bottomY), size: size,
                     weight: bottomLit ? Font.Weight.bold : Font.Weight.medium,
                     color: (bottomLit ? Color.accentColor : Color.primary).opacity(lines))
            }
        }
        guard chipsAlpha > 0 else { return }
        let low: UInt16 = LessonMath.combinations(cells: 2, sum: 4).first ?? 0
        let high: UInt16 = LessonMath.mirror(low)
        let lowLabel: String = LessonMath.digits(low).map { (d: Int) -> String in String(d) }.joined(separator: "+")
            + "=" + String(4)
        let highLabel: String = LessonMath.digits(high).reversed().map { (d: Int) -> String in String(d) }
            .joined(separator: "+") + "=" + String(LessonMath.mirrorSum(cells: 2, sum: 4))
        let y: CGFloat = s * 0.76
        chip(in: &context, lowLabel, at: CGPoint(x: s * 0.27, y: y), size: s * 0.05, alpha: chipsAlpha)
        chip(in: &context, highLabel, at: CGPoint(x: s * 0.73, y: y), size: s * 0.05, alpha: chipsAlpha)
        var arrow = Path()
        arrow.move(to: CGPoint(x: s * 0.44, y: y))
        arrow.addLine(to: CGPoint(x: s * 0.55, y: y))
        arrow.move(to: CGPoint(x: s * 0.52, y: y - 5))
        arrow.addLine(to: CGPoint(x: s * 0.55, y: y))
        arrow.addLine(to: CGPoint(x: s * 0.52, y: y + 5))
        stroke(in: &context, arrow, Color.accentColor.opacity(chipsAlpha), width: 2)
    }

    /// Bars 1–9: heights d (odd ones lit later) or d² (with each square above its bar and the total).
    private nonisolated static func digitBars(in context: inout GraphicsContext, s: CGFloat, p: Double,
                                              squares: Bool) {
        let grow: Double = window(p, 0, 0.5)
        let late: Double = window(p, 0.5, 1.0)
        let step: CGFloat = s * 0.095
        let width: CGFloat = s * 0.075
        let left: CGFloat = (s - (step * 8 + width)) / 2
        let base: CGFloat = s * 0.84
        let maxHeight: CGFloat = s * 0.6
        let maxValue: CGFloat = squares ? 81 : 9
        let label: CGFloat = s * 0.04
        for d in 1...9 {
            let value: Int = squares ? d * d : d
            let x: CGFloat = left + CGFloat(d - 1) * step
            let height: CGFloat = maxHeight * CGFloat(value) / maxValue * CGFloat(grow)
            let lit: Bool = squares || d % 2 == 1
            let rect = CGRect(x: x, y: base - height, width: width, height: height)
            if height > 0 {
                fill(in: &context, Path(roundedRect: rect, cornerRadius: 3), Color.secondary.opacity(0.35))
                if lit && late > 0 {
                    fill(in: &context, Path(roundedRect: rect, cornerRadius: 3), Color.accentColor.opacity(late))
                }
            }
            text(in: &context, String(d), at: CGPoint(x: x + width / 2, y: base + label), size: label,
                 weight: Font.Weight.semibold, color: lit && late > 0 ? Color.accentColor : Color.secondary)
            if squares && late > 0 {
                text(in: &context, String(value), at: CGPoint(x: x + width / 2, y: base - height - label * 0.8),
                     size: label * 0.85, weight: Font.Weight.medium, color: Color.primary.opacity(late))
            }
        }
        if squares && late > 0 {
            let total: String = "1+4+9+…+81 = " + String(LessonMath.squares(9))
            text(in: &context, total, at: CGPoint(x: left, y: s * 0.08), size: s * 0.05, weight: Font.Weight.semibold,
                 color: Color.accentColor.opacity(late), anchor: UnitPoint.leading)
        }
    }

    // MARK: - 1 加到 9

    /// Bars 1–9; then 9, 8, 7, 6 move onto 1, 2, 3, 4: four columns of 10 and the 5; then 4 × 10 + 5 = 45.
    private nonisolated static func gaussBars(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let grow: Double = window(p, 0, 0.4)
        let move: Double = window(p, 0.45, 0.85)
        let total: Double = window(p, 0.85, 1.0)
        let unit: CGFloat = s * 0.062
        let base: CGFloat = s * 0.9
        let width: CGFloat = s * 0.075
        let step: CGFloat = s * 0.095
        let left: CGFloat = (s - (step * 8 + width)) / 2
        let size: CGFloat = s * 0.034
        var partnerOf: [Int: Int] = [:]
        for pair in LessonMath.gaussPairs where pair.count == 2 {
            partnerOf[pair[1]] = pair[0]
        }
        for d in 1...9 {
            var x: CGFloat = left + CGFloat(d - 1) * step
            var bottom: CGFloat = base
            var color: Color = Color.accentColor
            if let q = partnerOf[d] {
                x = lerp(x, left + CGFloat(q - 1) * step, move)
                bottom = base - lerp(0, CGFloat(q) * unit, move)
                color = Color.orange
            }
            let height: CGFloat = CGFloat(d) * unit * CGFloat(grow)
            guard height > 0 else { continue }
            let rect = CGRect(x: x, y: bottom - height, width: width, height: height)
            fill(in: &context, Path(roundedRect: rect.insetBy(dx: 0, dy: 0.5), cornerRadius: 3), color)
            if height >= size * 1.2 {
                text(in: &context, String(d), at: CGPoint(x: rect.midX, y: rect.minY + size * 0.8), size: size,
                     weight: Font.Weight.bold, color: Color.white)
            }
        }
        guard total > 0 else { return }
        let middle: Int = LessonMath.gaussMiddle
        for pair in LessonMath.gaussPairs where pair.count == 2 {
            let x: CGFloat = left + CGFloat(pair[0] - 1) * step + width / 2
            let sum: Int = pair[0] + pair[1]
            text(in: &context, String(sum), at: CGPoint(x: x, y: base - CGFloat(sum) * unit - size), size: size,
                 weight: Font.Weight.semibold, color: Color.primary.opacity(total))
        }
        let formula: String = String(LessonMath.gaussPairs.count) + " × 10 + " + String(middle) + " = "
            + String(LessonMath.houseSum)
        text(in: &context, formula, at: CGPoint(x: s * 0.97, y: s * 0.12), size: s * 0.06,
             weight: Font.Weight.semibold, color: Color.accentColor.opacity(total), anchor: UnitPoint.trailing)
    }

    /// A staircase 1, 2, 3, … and the same one upside down on top: every column is one longer than the count.
    /// Labelled with the lesson's numbers (100 columns of 101), drawn with 10 steps.
    private nonisolated static func staircase(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let steps: Int = 10
        let grow: Double = window(p, 0, 0.45)
        let drop: Double = window(p, 0.5, 0.9)
        let label: Double = window(p, 0.85, 1.0)
        let width: CGFloat = s * 0.068
        let unit: CGFloat = s * 0.056
        let left: CGFloat = s * 0.1
        let base: CGFloat = s * 0.82
        let size: CGFloat = s * 0.036
        for k in 1...steps {
            let x: CGFloat = left + CGFloat(k - 1) * width
            let h: CGFloat = CGFloat(k) * unit * CGFloat(grow)
            if h > 0 {
                let rect = CGRect(x: x, y: base - h, width: width, height: h)
                fill(in: &context, Path(rect.insetBy(dx: 0.75, dy: 0)), Color.accentColor)
            }
            if drop > 0 {
                let top: CGFloat = CGFloat(steps + 1 - k) * unit
                let y: CGFloat = base - CGFloat(k) * unit - top - (1 - CGFloat(drop)) * s * 0.15
                let rect = CGRect(x: x, y: y, width: width, height: top)
                fill(in: &context, Path(rect.insetBy(dx: 0.75, dy: 0)), Color.orange.opacity(drop))
            }
        }
        let labels: [(Int, String)] = [(1, "1"), (2, "2"), (3, "3"), (6, "…"), (steps, "100")]
        for (k, string) in labels {
            let x: CGFloat = left + (CGFloat(k) - 0.5) * width
            text(in: &context, string, at: CGPoint(x: x, y: base + size), size: size, weight: Font.Weight.medium,
                 color: Color.secondary)
        }
        guard label > 0 else { return }
        let right: CGFloat = left + CGFloat(steps) * width + s * 0.03
        let topY: CGFloat = base - CGFloat(steps + 1) * unit
        var bracket = Path()
        bracket.move(to: CGPoint(x: right, y: topY))
        bracket.addLine(to: CGPoint(x: right + 6, y: topY))
        bracket.addLine(to: CGPoint(x: right + 6, y: base))
        bracket.addLine(to: CGPoint(x: right, y: base))
        stroke(in: &context, bracket, Color.primary.opacity(label), width: 1.5)
        text(in: &context, "101", at: CGPoint(x: right + 12, y: (topY + base) / 2), size: s * 0.05,
             weight: Font.Weight.semibold, color: Color.primary.opacity(label), anchor: UnitPoint.leading)
    }
}
