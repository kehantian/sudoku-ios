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

/// The drawings (nonisolated, like `ExplainBoardView`). Every number comes from `LessonMath` (Core) and is written with
/// the separators of the shown language (`number`, `regrouped`, `scientific`); no words are drawn except the localised
/// caption of the 4 x 4 boards (count.swap4, cover.matrix). The E5c drawings (正好一次, 开关和等式, 换个样子,
/// 更大的数独) are in the extension at the end of this file.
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
            roll(in: &context, s: s, p: p, text: MathFigures.regrouped(LessonMath.filledGridsText), people: false)
        case "count.ess":
            roll(in: &context, s: s, p: p, text: MathFigures.number(LessonMath.essentiallyDifferent), people: true)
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
        case "cover.floor":
            coverFloor(in: &context, s: s, p: p)
        case "cover.matrix":
            coverMatrix(in: &context, s: s, p: p, occurrence: occurrence, caption: caption)
        case "cover.links":
            coverLinks(in: &context, s: s, p: p)
        case "ip.switches":
            ipSwitches(in: &context, s: s, p: p)
        case "ip.equation":
            ipEquation(in: &context, s: s, p: p)
        case "ip.cage":
            ipCage(in: &context, s: s, p: p)
        case "sym.matrix":
            symMatrix(in: &context, s: s, p: p)
        case "sym.count":
            symCount(in: &context, s: s, p: p)
        case "sym.compose":
            symCompose(in: &context, s: s, p: p)
        case "growth.bars":
            growthBars(in: &context, s: s, p: p, occurrence: occurrence)
        default:
            break
        }
    }

    // MARK: - Numbers

    /// A whole number the way `locale` groups it: "3,359,232" in Chinese and English (as `LessonMath.grouped`),
    /// "3.359.232" in German. An English comma would read as a decimal comma in German, Spanish and French.
    nonisolated static func number(_ value: Int, locale: Locale = L10n.locale) -> String {
        return IntegerFormatStyle<Int>(locale: locale).format(value)
    }

    /// A Core text with ASCII comma groups, with the group separator of `locale` instead: for
    /// `LessonMath.filledGridsText`, whose 22 digits do not fit an `Int`.
    nonisolated static func regrouped(_ text: String, locale: Locale = L10n.locale) -> String {
        return text.replacingOccurrences(of: ",", with: locale.groupingSeparator ?? ",")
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
            text(in: &context, "≈ " + MathFigures.number(Int(perPerson)), at: CGPoint(x: s * 0.27, y: s * 0.32),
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
            text(in: &context, "≈ " + MathFigures.number(Int(ages)) + " ×", at: CGPoint(x: s * 0.27, y: s * 0.66),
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

// MARK: - teach E5c drawings (COPY-E5-E6-FINAL §3.3)

extension MathFigures {

    // MARK: Shared glyphs

    /// A toggle switch: a capsule `width` wide with a knob; `on` 0...1 slides the knob right and fills the capsule.
    private nonisolated static func toggle(in context: inout GraphicsContext, at center: CGPoint, width: CGFloat,
                                           on: Double, color: Color) {
        let height: CGFloat = width * 0.56
        let rect = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        let capsule = Path(roundedRect: rect, cornerRadius: height / 2)
        fill(in: &context, capsule, Color.secondary.opacity(0.25))
        if on > 0 {
            fill(in: &context, capsule, color.opacity(on))
        }
        let knob: CGFloat = height * 0.78
        let inset: CGFloat = (height - knob) / 2
        let x: CGFloat = lerp(rect.minX + inset, rect.maxX - inset - knob, on)
        let knobRect = CGRect(x: x, y: rect.minY + inset, width: knob, height: knob)
        fill(in: &context, Path(ellipseIn: knobRect), Color.white)
        stroke(in: &context, Path(ellipseIn: knobRect), Color.black.opacity(0.12), width: 0.5)
    }

    /// A small arrow head at `tip`, pointing along `from` → `tip`.
    private nonisolated static func arrowHead(in context: inout GraphicsContext, from: CGPoint, tip: CGPoint,
                                              size: CGFloat, color: Color) {
        let dx: CGFloat = tip.x - from.x
        let dy: CGFloat = tip.y - from.y
        let length: CGFloat = max(sqrt(dx * dx + dy * dy), 0.001)
        let ux: CGFloat = dx / length
        let uy: CGFloat = dy / length
        var head = Path()
        head.move(to: CGPoint(x: tip.x - ux * size - uy * size * 0.6, y: tip.y - uy * size + ux * size * 0.6))
        head.addLine(to: tip)
        head.addLine(to: CGPoint(x: tip.x - ux * size + uy * size * 0.6, y: tip.y - uy * size - ux * size * 0.6))
        stroke(in: &context, head, color, width: 2)
    }

    /// The digits of a 4 x 4 board in a grid with 2 x 2 boxes; `lit(cell)` draws a cell's digit in the accent colour.
    private nonisolated static func board4(in context: inout GraphicsContext, _ values: [UInt8], origin: CGPoint,
                                           cell: CGFloat, alpha: Double, lit: (Int) -> Bool) {
        guard alpha > 0 else { return }
        let n: Int = 4
        for i in 0..<(n * n) where i < values.count {
            let rect: CGRect = cellRect(origin: origin, row: i / n, column: i % n, cell: cell)
            let isLit: Bool = lit(i)
            if isLit {
                fill(in: &context, Path(rect), Color.accentColor.opacity(0.16 * alpha))
            }
            text(in: &context, String(values[i]), at: CGPoint(x: rect.midX, y: rect.midY), size: cell * 0.5,
                 weight: Font.Weight.medium, color: (isLit ? Color.accentColor : Color.primary).opacity(alpha))
        }
        grid(in: &context, origin: origin, n: n, cell: cell, box: 2)
    }

    /// A move glyph: two rows with a swap arrow (0), two columns (1), or a square with its diagonal (2).
    private nonisolated static func moveGlyph(in context: inout GraphicsContext, _ kind: Int, at center: CGPoint,
                                              size: CGFloat, color: Color) {
        let h: CGFloat = size / 2
        var path = Path()
        switch kind {
        case 0:
            path.move(to: CGPoint(x: center.x - h, y: center.y - h * 0.5))
            path.addLine(to: CGPoint(x: center.x + h * 0.4, y: center.y - h * 0.5))
            path.move(to: CGPoint(x: center.x - h, y: center.y + h * 0.5))
            path.addLine(to: CGPoint(x: center.x + h * 0.4, y: center.y + h * 0.5))
            path.move(to: CGPoint(x: center.x + h * 0.8, y: center.y - h * 0.7))
            path.addLine(to: CGPoint(x: center.x + h * 0.8, y: center.y + h * 0.7))
        case 1:
            path.move(to: CGPoint(x: center.x - h * 0.5, y: center.y - h))
            path.addLine(to: CGPoint(x: center.x - h * 0.5, y: center.y + h * 0.4))
            path.move(to: CGPoint(x: center.x + h * 0.5, y: center.y - h))
            path.addLine(to: CGPoint(x: center.x + h * 0.5, y: center.y + h * 0.4))
            path.move(to: CGPoint(x: center.x - h * 0.7, y: center.y + h * 0.8))
            path.addLine(to: CGPoint(x: center.x + h * 0.7, y: center.y + h * 0.8))
        default:
            path.addRect(CGRect(x: center.x - h, y: center.y - h, width: size, height: size))
            path.move(to: CGPoint(x: center.x - h, y: center.y - h))
            path.addLine(to: CGPoint(x: center.x + h, y: center.y + h))
        }
        stroke(in: &context, path, color, width: 2)
    }

    // MARK: 正好一次

    /// A 4 x 4 floor covered by 8 tiles, laid one by one: every square is covered exactly once.
    private nonisolated static func coverFloor(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let n: Int = 4
        let cell: CGFloat = s * 0.18
        let origin = CGPoint(x: (s - cell * 4) / 2, y: (s - cell * 4) / 2)
        // (row, column, horizontal): rows 1–4 and columns 1–4 tiled by dominoes.
        let tiles: [(Int, Int, Bool)] = [(0, 0, true), (0, 2, false), (0, 3, false), (1, 0, false), (1, 1, false),
                                         (2, 2, true), (3, 0, true), (3, 2, true)]
        let palette: [Color] = [Color.orange, Color.teal, Color.indigo, Color.green]
        for r in 0..<n {
            for c in 0..<n {
                let rect: CGRect = cellRect(origin: origin, row: r, column: c, cell: cell)
                stroke(in: &context, Path(rect.insetBy(dx: 2, dy: 2)), Color.secondary.opacity(0.35), width: 1)
            }
        }
        for (k, tile) in tiles.enumerated() {
            let start: Double = 0.9 * Double(k) / Double(tiles.count)
            let alpha: Double = window(p, start, start + 0.12)
            if alpha <= 0 { continue }
            let width: CGFloat = tile.2 ? cell * 2 : cell
            let height: CGFloat = tile.2 ? cell : cell * 2
            let drop: CGFloat = (1 - CGFloat(alpha)) * cell * 0.3
            let rect = CGRect(x: origin.x + CGFloat(tile.1) * cell + 3, y: origin.y + CGFloat(tile.0) * cell + 3 - drop,
                              width: width - 6, height: height - 6)
            fill(in: &context, Path(roundedRect: rect, cornerRadius: 6), palette[k % palette.count].opacity(0.8 * alpha))
        }
        let frame = CGRect(x: origin.x, y: origin.y, width: cell * 4, height: cell * 4)
        stroke(in: &context, Path(roundedRect: frame, cornerRadius: 4), Theme.boxLine, width: 2)
    }

    /// Colours of the four kinds of rules (cell, row-digit, column-digit, box-digit).
    private nonisolated static func ruleColor(_ group: Int) -> Color {
        let palette: [Color] = [Color.accentColor, Color.orange, Color.green, Color.purple]
        return palette[((group % palette.count) + palette.count) % palette.count]
    }

    /// The 4 x 4 exact-cover matrix: 64 choices (rows) x 64 rules (columns, four coloured groups), 4 ticks per row.
    /// 1st card: the ticks appear row by row; 2nd: one choice lit; 3rd: the 16 choices of a solution lit, every
    /// column once. Caption 「小棋盘示意」.
    private nonisolated static func coverMatrix(in context: inout GraphicsContext, s: CGFloat, p: Double,
                                                occurrence: Int, caption: String) {
        let n: Int = LessonMath.coverFigureSize
        let box: Int = LessonMath.coverFigureBox
        let rows: Int = LessonMath.coverChoices(n)
        let columns: Int = LessonMath.coverConditions(n)
        let side: CGFloat = s * 0.74
        let left: CGFloat = (s - side) / 2
        let top: CGFloat = s * 0.1
        let cw: CGFloat = side / CGFloat(columns)
        let ch: CGFloat = side / CGFloat(rows)
        // The four rule groups as coloured strips above the matrix.
        for g in 0..<4 {
            let strip = CGRect(x: left + CGFloat(g * n * n) * cw, y: top - s * 0.035, width: CGFloat(n * n) * cw - 2,
                               height: s * 0.02)
            fill(in: &context, Path(roundedRect: strip, cornerRadius: 2), ruleColor(g).opacity(0.7))
        }
        let frame = CGRect(x: left, y: top, width: side, height: side)
        fill(in: &context, Path(frame), Color.secondary.opacity(0.06))
        var lit: Set<Int> = []
        if occurrence == 1 {
            lit = [LessonMath.coverLitChoice]
        } else if occurrence >= 2 {
            lit = Set(LessonMath.coverSolutionRows(LessonMath.swap4, size: n))
        }
        let litAlpha: Double = window(p, 0.2, 0.9)
        for choice in 0..<rows {
            let cellIndex: Int = choice / n
            let digit: Int = choice % n + 1
            let ticks: [Int] = LessonMath.coverColumns(row: cellIndex / n, column: cellIndex % n, digit: digit,
                                                       size: n, box: box)
            let isLit: Bool = lit.contains(choice)
            var alpha: Double = 1
            if occurrence == 0 {
                let start: Double = 0.9 * Double(choice) / Double(rows)
                alpha = window(p, start, start + 0.08)
            } else if !isLit {
                alpha = 1 - 0.6 * litAlpha
            }
            if alpha <= 0 { continue }
            let y: CGFloat = top + CGFloat(choice) * ch
            if isLit && litAlpha > 0 {
                let band = CGRect(x: left, y: y, width: side, height: ch)
                fill(in: &context, Path(band), Color.accentColor.opacity(0.18 * litAlpha))
            }
            for k in ticks {
                let rect = CGRect(x: left + CGFloat(k) * cw + cw * 0.1, y: y + ch * 0.1, width: cw * 0.8,
                                  height: ch * 0.8)
                let group: Int = k / (n * n)
                let color: Color = isLit && litAlpha > 0 ? Color.accentColor : ruleColor(group)
                fill(in: &context, Path(rect), color.opacity(alpha))
            }
        }
        stroke(in: &context, Path(frame), Theme.boxLine, width: 1.5)
        text(in: &context, caption, at: CGPoint(x: s / 2, y: top + side + s * 0.07), size: s * 0.045,
             weight: Font.Weight.regular, color: Color.secondary)
    }

    /// Five linked nodes; the middle one is unhooked (its neighbours link past it) and hooked back again.
    private nonisolated static func coverLinks(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let count: Int = 5
        let lift: Double = min(window(p, 0.05, 0.4), 1 - window(p, 0.6, 0.95))
        let base: CGFloat = s * 0.58
        let r: CGFloat = s * 0.055
        var centers: [CGPoint] = []
        for k in 0..<count {
            let x: CGFloat = s * 0.14 + CGFloat(k) * s * 0.18
            let y: CGFloat = k == 2 ? base - CGFloat(lift) * s * 0.3 : base
            centers.append(CGPoint(x: x, y: y))
        }
        for k in 0..<(count - 1) {
            let a: CGPoint = centers[k]
            let b: CGPoint = centers[k + 1]
            let touchesMiddle: Bool = k == 1 || k == 2
            var path = Path()
            path.move(to: a)
            path.addLine(to: b)
            if touchesMiddle {
                let dash: [CGFloat] = lift > 0 ? [5, 4] : []
                let shade: Color = Color.secondary.opacity(0.4 + 0.5 * (1 - lift))
                context.stroke(path, with: GraphicsContext.Shading.color(shade),
                               style: StrokeStyle(lineWidth: 2.5, dash: dash))
            } else {
                stroke(in: &context, path, Color.secondary.opacity(0.9), width: 2.5)
            }
        }
        if lift > 0 {
            var bypass = Path()
            let a: CGPoint = centers[1]
            let b: CGPoint = centers[3]
            bypass.move(to: CGPoint(x: a.x, y: a.y + r))
            bypass.addQuadCurve(to: CGPoint(x: b.x, y: b.y + r), control: CGPoint(x: (a.x + b.x) / 2, y: base + s * 0.16))
            stroke(in: &context, bypass, Color.accentColor.opacity(lift), width: 3)
        }
        for (k, center) in centers.enumerated() {
            let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
            let color: Color = k == 2 ? Color.orange : Color.accentColor
            fill(in: &context, Path(ellipseIn: rect), color)
            text(in: &context, String(k + 1), at: center, size: r, weight: Font.Weight.bold, color: Color.white)
        }
    }

    // MARK: 开关和等式

    /// Three rows of 9 switches that turn on here and there, under the number 729.
    private nonisolated static func ipSwitches(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let total: Double = window(p, 0, 0.3)
        text(in: &context, MathFigures.number(LessonMath.coverChoices(9)), at: CGPoint(x: s / 2, y: s * 0.18),
             size: s * 0.1, weight: Font.Weight.semibold, color: Color.accentColor.opacity(max(total, 0.25)))
        let width: CGFloat = s * 0.08
        for row in 0..<3 {
            for column in 0..<9 {
                let k: Int = row * 9 + column
                let center = CGPoint(x: s * 0.1 + CGFloat(column) * s * 0.1, y: s * 0.4 + CGFloat(row) * s * 0.13)
                let isOn: Bool = (k * 7 + row) % 5 == 0
                let start: Double = 0.2 + 0.7 * Double(k) / 27
                let on: Double = isOn ? window(p, start, start + 0.1) : 0
                toggle(in: &context, at: center, width: width, on: on, color: Color.accentColor)
            }
        }
        text(in: &context, "…", at: CGPoint(x: s / 2, y: s * 0.84), size: s * 0.07, weight: Font.Weight.bold,
             color: Color.secondary)
    }

    /// One cell's 9 switches (digits 1–9): exactly one turns on, and the 0s and the 1 add up to 1.
    private nonisolated static func ipEquation(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let digit: Int = LessonMath.ipEquationDigit
        let on: Double = window(p, 0.15, 0.5)
        let sum: Double = window(p, 0.55, 0.95)
        // The cell, filled with the digit once its switch is on.
        let cell: CGFloat = s * 0.16
        let cellRectangle = CGRect(x: (s - cell) / 2, y: s * 0.1, width: cell, height: cell)
        fill(in: &context, Path(roundedRect: cellRectangle, cornerRadius: 6), Color.secondary.opacity(0.08))
        stroke(in: &context, Path(roundedRect: cellRectangle, cornerRadius: 6), Theme.boxLine, width: 2)
        if on > 0 {
            text(in: &context, String(digit), at: CGPoint(x: cellRectangle.midX, y: cellRectangle.midY),
                 size: cell * 0.55, weight: Font.Weight.medium, color: Color.accentColor.opacity(on))
        }
        var terms: [String] = []
        for d in 1...9 {
            let x: CGFloat = s * 0.1 + CGFloat(d - 1) * s * 0.1
            text(in: &context, String(d), at: CGPoint(x: x, y: s * 0.4), size: s * 0.045, weight: Font.Weight.semibold,
                 color: d == digit ? Color.accentColor : Color.secondary)
            toggle(in: &context, at: CGPoint(x: x, y: s * 0.5), width: s * 0.08, on: d == digit ? on : 0,
                   color: Color.accentColor)
            terms.append(d == digit ? "1" : "0")
        }
        guard sum > 0 else { return }
        let equation: String = terms.joined(separator: "+") + " = 1"
        text(in: &context, equation, at: CGPoint(x: s / 2, y: s * 0.7), size: s * 0.05, weight: Font.Weight.semibold,
             color: Color.primary.opacity(sum))
    }

    /// A 2-cell cage of 10: each cell's 9 switches weighted by their digit; 3 and 7 are on, and 3 + 7 = 10.
    private nonisolated static func ipCage(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let digits: [Int] = LessonMath.ipCageDigits
        let late: Double = window(p, 0.65, 1.0)
        let cell: CGFloat = s * 0.1
        let rowY: [CGFloat] = [s * 0.3, s * 0.52]
        let outline = CGRect(x: s * 0.04, y: rowY[0] - cell / 2 - 6, width: cell + 12,
                             height: rowY[1] - rowY[0] + cell + 12)
        context.stroke(Path(roundedRect: outline, cornerRadius: 4),
                       with: GraphicsContext.Shading.color(Color.accentColor),
                       style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        text(in: &context, String(LessonMath.ipCageSum), at: CGPoint(x: outline.minX + 3, y: outline.minY - s * 0.03),
             size: s * 0.04, weight: Font.Weight.bold, color: Color.accentColor, anchor: UnitPoint.leading)
        for (k, y) in rowY.enumerated() where k < digits.count {
            let on: Double = window(p, 0.15 + 0.2 * Double(k), 0.4 + 0.2 * Double(k))
            let box = CGRect(x: s * 0.04 + 6, y: y - cell / 2, width: cell, height: cell)
            stroke(in: &context, Path(box), Theme.boxLine, width: 1.5)
            if on > 0 {
                text(in: &context, String(digits[k]), at: CGPoint(x: box.midX, y: box.midY), size: cell * 0.55,
                     weight: Font.Weight.medium, color: Color.accentColor.opacity(on))
            }
            for d in 1...9 {
                let x: CGFloat = s * 0.24 + CGFloat(d - 1) * s * 0.085
                let isDigit: Bool = d == digits[k]
                text(in: &context, String(d), at: CGPoint(x: x, y: y - s * 0.055), size: s * 0.032,
                     weight: Font.Weight.semibold, color: isDigit ? Color.accentColor : Color.secondary)
                toggle(in: &context, at: CGPoint(x: x, y: y + s * 0.01), width: s * 0.068, on: isDigit ? on : 0,
                       color: Color.accentColor)
            }
        }
        guard late > 0 else { return }
        let parts: [String] = digits.map { (d: Int) -> String in String(d) }
        let equation: String = parts.joined(separator: " + ") + " = " + String(LessonMath.ipCageSum)
        text(in: &context, equation, at: CGPoint(x: s / 2, y: s * 0.78), size: s * 0.08, weight: Font.Weight.semibold,
             color: Color.accentColor.opacity(late))
    }

    // MARK: 换个样子

    /// Top: the permutation matrix × the board = the board with rows 1 and 2 swapped. Bottom: the board and its
    /// mirror (transpose), the diagonal dashed.
    private nonisolated static func symMatrix(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let n: Int = 4
        let lines: [Int] = SymmetryExercise.swappedLines
        let matrix: [Int] = LessonMath.permutationMatrix(size: n, swapping: lines[0], lines[1])
        let start: [UInt8] = LessonMath.swap4
        let swapped: [UInt8] = LessonMath.swapRows(start, size: n, lines[0], lines[1])
        let mirrored: [UInt8] = SymmetryExercise.transpose(start, size: n)
        let first: Double = window(p, 0, 0.3)
        let product: Double = window(p, 0.2, 0.5)
        let mirror: Double = window(p, 0.55, 0.95)
        let cell: CGFloat = s * 0.055
        let top: CGFloat = s * 0.1
        let pOrigin = CGPoint(x: s * 0.05, y: top)
        if first > 0 {
            for i in 0..<(n * n) where i < matrix.count {
                let rect: CGRect = cellRect(origin: pOrigin, row: i / n, column: i % n, cell: cell)
                let one: Bool = matrix[i] == 1
                text(in: &context, String(matrix[i]), at: CGPoint(x: rect.midX, y: rect.midY), size: cell * 0.55,
                     weight: one ? Font.Weight.bold : Font.Weight.regular,
                     color: (one ? Color.accentColor : Color.secondary).opacity(first))
            }
            grid(in: &context, origin: pOrigin, n: n, cell: cell, box: 0)
            text(in: &context, "×", at: CGPoint(x: s * 0.33, y: top + cell * 2), size: s * 0.06,
                 weight: Font.Weight.semibold, color: Color.primary.opacity(first))
            board4(in: &context, start, origin: CGPoint(x: s * 0.38, y: top), cell: cell, alpha: first,
                   lit: { (_: Int) -> Bool in false })
        }
        if product > 0 {
            text(in: &context, "=", at: CGPoint(x: s * 0.66, y: top + cell * 2), size: s * 0.06,
                 weight: Font.Weight.semibold, color: Color.primary.opacity(product))
            board4(in: &context, swapped, origin: CGPoint(x: s * 0.71, y: top), cell: cell, alpha: product,
                   lit: { (i: Int) -> Bool in lines.contains(i / n) })
        }
        guard mirror > 0 else { return }
        let big: CGFloat = s * 0.07
        let bottom: CGFloat = s * 0.52
        let leftOrigin = CGPoint(x: s * 0.08, y: bottom)
        let rightOrigin = CGPoint(x: s * 0.64, y: bottom)
        board4(in: &context, start, origin: leftOrigin, cell: big, alpha: mirror, lit: { (_: Int) -> Bool in false })
        board4(in: &context, mirrored, origin: rightOrigin, cell: big, alpha: mirror,
               lit: { (i: Int) -> Bool in i / n != i % n })
        for origin in [leftOrigin, rightOrigin] {
            var diagonal = Path()
            diagonal.move(to: origin)
            diagonal.addLine(to: CGPoint(x: origin.x + big * 4, y: origin.y + big * 4))
            context.stroke(diagonal, with: GraphicsContext.Shading.color(Color.orange.opacity(mirror)),
                           style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
        }
        let y: CGFloat = bottom + big * 2
        var arrow = Path()
        arrow.move(to: CGPoint(x: s * 0.42, y: y))
        arrow.addLine(to: CGPoint(x: s * 0.58, y: y))
        stroke(in: &context, arrow, Color.accentColor.opacity(mirror), width: 2)
        arrowHead(in: &context, from: CGPoint(x: s * 0.42, y: y), tip: CGPoint(x: s * 0.58, y: y), size: 8,
                  color: Color.accentColor.opacity(mirror))
    }

    /// 1,296 (rows) × 1,296 (columns) × 2 (mirror) = 3,359,232, line by line.
    private nonisolated static func symCount(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let rows: String = MathFigures.number(LessonMath.rowOrders)
        let lines: [(String, Int, Double, Double)] = [(rows, 0, 0, 0.25), ("× " + rows, 1, 0.25, 0.5),
                                                      ("× 2", 2, 0.5, 0.7)]
        let size: CGFloat = s * 0.085
        for (k, line) in lines.enumerated() {
            let alpha: Double = window(p, line.2, line.3)
            if alpha <= 0 { continue }
            let y: CGFloat = s * (0.18 + 0.18 * CGFloat(k))
            moveGlyph(in: &context, line.1, at: CGPoint(x: s * 0.17, y: y), size: s * 0.08,
                      color: Color.accentColor.opacity(alpha))
            text(in: &context, line.0, at: CGPoint(x: s * 0.88, y: y), size: size, weight: Font.Weight.semibold,
                 color: Color.primary.opacity(alpha), anchor: UnitPoint.trailing)
        }
        let total: Double = window(p, 0.7, 1.0)
        guard total > 0 else { return }
        var rule = Path()
        rule.move(to: CGPoint(x: s * 0.3, y: s * 0.67))
        rule.addLine(to: CGPoint(x: s * 0.88, y: s * 0.67))
        stroke(in: &context, rule, Color.primary.opacity(total), width: 1.5)
        text(in: &context, "= " + MathFigures.number(LessonMath.symmetries), at: CGPoint(x: s * 0.88, y: s * 0.78),
             size: size, weight: Font.Weight.bold, color: Color.accentColor.opacity(total), anchor: UnitPoint.trailing)
    }

    /// Three boards: swap rows, then mirror; the two moves together are one move (arc above), and it can be undone
    /// (arc below).
    private nonisolated static func symCompose(in context: inout GraphicsContext, s: CGFloat, p: Double) {
        let n: Int = 4
        let a: [UInt8] = LessonMath.swap4
        let b: [UInt8] = SymmetryExercise.applying(SymmetryMove.swapRows, to: a, size: n)
        let c: [UInt8] = SymmetryExercise.applying(SymmetryMove.mirror, to: b, size: n)
        let cell: CGFloat = s * 0.05
        let top: CGFloat = s * 0.38
        let xs: [CGFloat] = [s * 0.05, s * 0.4, s * 0.75]
        let boards: [[UInt8]] = [a, b, c]
        let steps: [Double] = [window(p, 0, 0.15), window(p, 0.1, 0.3), window(p, 0.25, 0.45)]
        for k in 0..<3 {
            board4(in: &context, boards[k], origin: CGPoint(x: xs[k], y: top), cell: cell, alpha: steps[k],
                   lit: { (_: Int) -> Bool in false })
        }
        let midY: CGFloat = top + cell * 2
        for k in 0..<2 where steps[k + 1] > 0 {
            let from = CGPoint(x: xs[k] + cell * 4 + 6, y: midY)
            let to = CGPoint(x: xs[k + 1] - 6, y: midY)
            var path = Path()
            path.move(to: from)
            path.addLine(to: to)
            let color: Color = Color.secondary.opacity(steps[k + 1])
            stroke(in: &context, path, color, width: 2)
            arrowHead(in: &context, from: from, tip: to, size: 6, color: color)
            moveGlyph(in: &context, k == 0 ? 0 : 2, at: CGPoint(x: (from.x + to.x) / 2, y: midY - s * 0.06),
                      size: s * 0.04, color: color)
        }
        let together: Double = window(p, 0.45, 0.7)
        if together > 0 {
            let from = CGPoint(x: xs[0] + cell * 2, y: top - 6)
            let to = CGPoint(x: xs[2] + cell * 2, y: top - 6)
            let control = CGPoint(x: (from.x + to.x) / 2, y: top - s * 0.3)
            var arc = Path()
            arc.move(to: from)
            arc.addQuadCurve(to: to, control: control)
            let color: Color = Color.accentColor.opacity(together)
            stroke(in: &context, arc, color, width: 2.5)
            arrowHead(in: &context, from: control, tip: to, size: 8, color: color)
        }
        let back: Double = window(p, 0.7, 0.95)
        if back > 0 {
            let from = CGPoint(x: xs[2] + cell * 2, y: top + cell * 4 + 6)
            let to = CGPoint(x: xs[0] + cell * 2, y: top + cell * 4 + 6)
            let control = CGPoint(x: (from.x + to.x) / 2, y: top + cell * 4 + s * 0.3)
            var arc = Path()
            arc.move(to: from)
            arc.addQuadCurve(to: to, control: control)
            let color: Color = Color.orange.opacity(back)
            stroke(in: &context, arc, color, width: 2.5)
            arrowHead(in: &context, from: control, tip: to, size: 8, color: color)
        }
    }

    // MARK: 更大的数独

    /// 1st and 4th card: the four boards side by side with their sizes and cells (4th: 9 x 9 lit, the others dim).
    /// 2nd: bars of the choices (log scale). 3rd: bars of the filled grids (log scale; 16 x 16 and 25 x 25 unknown,
    /// dashed with 「?」).
    private nonisolated static func growthBars(in context: inout GraphicsContext, s: CGFloat, p: Double,
                                               occurrence: Int) {
        switch occurrence {
        case 1:
            let values: [Double?] = LessonMath.growthBoxes.map { (b: Int) -> Double? in
                log10(Double(LessonMath.growthChoices(b)))
            }
            let labels: [String] = LessonMath.growthBoxes.map { (b: Int) -> String in
                MathFigures.number(LessonMath.growthChoices(b))
            }
            logBars(in: &context, s: s, p: p, values: values, labels: labels, top: 5)
        case 2:
            let values: [Double?] = LessonMath.growthBoxes.map { (b: Int) -> Double? in
                LessonMath.growthGridsLog10(b)
            }
            let labels: [String] = LessonMath.growthBoxes.map { (b: Int) -> String in
                if b == 2 {
                    return MathFigures.number(LessonMath.filledGrids4)
                }
                if b == 3 {
                    return MathFigures.scientific(LessonMath.filledGrids)
                }
                return "?"
            }
            logBars(in: &context, s: s, p: p, values: values, labels: labels, top: 24)
        default:
            growthBoards(in: &context, s: s, p: p, highlightNine: occurrence >= 3)
        }
    }

    /// "≈ 6.7 × 10²¹" (two significant digits), with the decimal separator of `locale`: "≈ 6,7 × 10²¹" in German.
    nonisolated static func scientific(_ value: Double, locale: Locale = L10n.locale) -> String {
        guard value >= 10 else { return String(Int(value.rounded())) }
        var exponent: Int = Int(floor(log10(value)))
        var mantissa: Int = Int((value / pow(10, Double(exponent - 1))).rounded())
        if mantissa >= 100 {
            mantissa /= 10
            exponent += 1
        }
        let superscripts: [Character] = ["⁰", "¹", "²", "³", "⁴", "⁵", "⁶", "⁷", "⁸", "⁹"]
        var power: String = ""
        for ch in String(exponent) {
            if let d = ch.wholeNumberValue {
                power.append(superscripts[d])
            }
        }
        let point: String = locale.decimalSeparator ?? "."
        return "≈ " + String(mantissa / 10) + point + String(mantissa % 10) + " × 10" + power
    }

    /// Size names "4×4" … "25×25" under the four columns.
    private nonisolated static func sizeLabels(in context: inout GraphicsContext, s: CGFloat, centers: [CGFloat],
                                               y: CGFloat, alpha: Double) {
        for (k, box) in LessonMath.growthBoxes.enumerated() where k < centers.count {
            let side: Int = LessonMath.growthSide(box)
            text(in: &context, String(side) + "×" + String(side), at: CGPoint(x: centers[k], y: y), size: s * 0.042,
                 weight: Font.Weight.semibold, color: Color.secondary.opacity(alpha))
        }
    }

    private nonisolated static func growthBoards(in context: inout GraphicsContext, s: CGFloat, p: Double,
                                                 highlightNine: Bool) {
        let widths: [CGFloat] = [s * 0.12, s * 0.17, s * 0.22, s * 0.27]
        let gap: CGFloat = s * 0.035
        let total: CGFloat = widths.reduce(0, +) + gap * 3
        var x: CGFloat = (s - total) / 2
        let base: CGFloat = s * 0.62
        var centers: [CGFloat] = []
        let boxes: [Int] = LessonMath.growthBoxes
        for (k, width) in widths.enumerated() where k < boxes.count {
            let box: Int = boxes[k]
            let side: Int = LessonMath.growthSide(box)
            let alpha: Double = window(p, 0.15 * Double(k), 0.15 * Double(k) + 0.25)
            centers.append(x + width / 2)
            if alpha > 0 {
                let dim: Bool = highlightNine && box != 3
                var sub = context
                sub.opacity = alpha * (dim ? 0.35 : 1)
                let origin = CGPoint(x: x, y: base - width)
                grid(in: &sub, origin: origin, n: side, cell: width / CGFloat(side), box: box)
                if highlightNine && box == 3 {
                    let frame = CGRect(x: origin.x - 4, y: origin.y - 4, width: width + 8, height: width + 8)
                    stroke(in: &sub, Path(roundedRect: frame, cornerRadius: 6), Color.accentColor, width: 3)
                }
            }
            x += width + gap
        }
        sizeLabels(in: &context, s: s, centers: centers, y: base + s * 0.06, alpha: 1)
        let cellsAlpha: Double = window(p, 0.65, 1.0)
        guard cellsAlpha > 0 else { return }
        for (k, box) in boxes.enumerated() where k < centers.count {
            let dim: Bool = highlightNine && box != 3
            text(in: &context, MathFigures.number(LessonMath.growthCells(box)), at: CGPoint(x: centers[k], y: base + s * 0.14),
                 size: s * 0.055, weight: Font.Weight.bold,
                 color: Color.accentColor.opacity(cellsAlpha * (dim ? 0.35 : 1)))
        }
    }

    /// Four bars on a log scale (0...`top` powers of ten); a nil value is drawn as a dashed bar to the top.
    private nonisolated static func logBars(in context: inout GraphicsContext, s: CGFloat, p: Double, values: [Double?],
                                            labels: [String], top: Double) {
        let grow: Double = window(p, 0, 0.7)
        let late: Double = window(p, 0.55, 1.0)
        let base: CGFloat = s * 0.78
        let maxHeight: CGFloat = s * 0.56
        let width: CGFloat = s * 0.12
        var centers: [CGFloat] = []
        for k in 0..<values.count {
            let center: CGFloat = s * (0.17 + 0.22 * CGFloat(k))
            centers.append(center)
            let rect: CGRect
            if let value = values[k] {
                let height: CGFloat = maxHeight * CGFloat(min(max(value / top, 0), 1)) * CGFloat(grow)
                rect = CGRect(x: center - width / 2, y: base - height, width: width, height: height)
                if height > 0 {
                    fill(in: &context, Path(roundedRect: rect, cornerRadius: 4), Color.accentColor)
                }
            } else {
                let height: CGFloat = maxHeight * CGFloat(grow)
                rect = CGRect(x: center - width / 2, y: base - height, width: width, height: height)
                if height > 0 {
                    context.stroke(Path(roundedRect: rect, cornerRadius: 4),
                                   with: GraphicsContext.Shading.color(Color.secondary),
                                   style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                }
            }
            if late > 0 && k < labels.count {
                let size: CGFloat = labels[k].count > 8 ? s * 0.034 : s * 0.045
                text(in: &context, labels[k], at: CGPoint(x: center, y: rect.minY - s * 0.04), size: size,
                     weight: Font.Weight.semibold, color: Color.primary.opacity(late))
            }
        }
        var axis = Path()
        axis.move(to: CGPoint(x: s * 0.05, y: base))
        axis.addLine(to: CGPoint(x: s * 0.95, y: base))
        stroke(in: &context, axis, Color.secondary.opacity(0.6), width: 1)
        sizeLabels(in: &context, s: s, centers: centers, y: base + s * 0.05, alpha: 1)
    }
}
