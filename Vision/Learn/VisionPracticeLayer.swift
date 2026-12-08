import SwiftUI
import Accessibility
import SudokuCore

/// A technique lesson's practice card (learn-infinite plan v2 §4.3, KT decision D-L8, slice S4), the visionOS
/// counterpart of iOS `PracticeBoardView`: the board of the real step, read-only, drawn by `VisionFigureBoard` (hidden
/// from VoiceOver), under a 9 × 9 grid of transparent cell buttons, 60 × 60 pt on the 540 pt figure
/// (`practice_cell_<0…80>`, row-major). Each cell is its own VoiceOver button labelled `S.practiceCellLabel`, with the
/// selected trait once found (iOS `PracticeRow`). Found cells get the target fill, the last wrong tap the wrong fill
/// until the next tap. The state lives in the shared `LessonModel` (`LessonPractice`): never saved, no game touched.
struct VisionPracticeLayer: View {
    let practice: LessonPractice
    let scene: ExplainScene
    /// Side of the whole board (540 pt: 60 pt cells).
    let side: CGFloat
    let tap: (Int) -> Void

    /// One cell's side on a board of `side` (the board's own rounding, `VisionFigureBoard`).
    static func cellSide(_ side: CGFloat) -> CGFloat {
        return floor(side / 9 * 2) / 2
    }

    /// The frame the board draws: the practice scene as one still stage without marks.
    static func frame(_ scene: ExplainScene) -> VisionFigureFrame? {
        return VisionFigureFrame.make(stages: [scene], marks: FigureMarks.none, progress: 1)
    }

    var body: some View {
        let cell: CGFloat = VisionPracticeLayer.cellSide(side)
        let total: CGFloat = cell * 9
        ZStack(alignment: .topLeading) {
            VisionFigureBoard(figure: VisionPracticeLayer.frame(scene), side: side, label: S.lessonFigure,
                              labelled: false)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            VStack(spacing: 0) {
                ForEach(0..<9, id: \.self) { (row: Int) in
                    HStack(spacing: 0) {
                        ForEach(0..<9, id: \.self) { (column: Int) in
                            cellButton(row * 9 + column, size: cell)
                        }
                    }
                }
            }
        }
        .frame(width: total, height: total)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("practice_board")
    }

    private func cellButton(_ index: Int, size: CGFloat) -> some View {
        let found: Bool = practice.found.contains(index)
        return Button {
            tap(index)
        } label: {
            Rectangle()
                .fill(Color.white.opacity(0.001))
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contentShape(.hoverEffect, Rectangle())
        .hoverEffect(.highlight)
        .accessibilityLabel(VisionPracticeLayer.cellLabel(practice, index))
        .accessibilityAddTraits(found ? .isSelected : [])
        .accessibilityIdentifier("practice_cell_\(index)")
    }

    /// 「第 5 行第 6 列，空」 / 「…，3」, plus 「，已找到」 on a found cell (iOS `PracticeRow.cellButton`).
    static func cellLabel(_ practice: LessonPractice, _ index: Int) -> String {
        let values: [UInt8] = practice.board.values
        let value: UInt8 = index >= 0 && index < values.count ? values[index] : 0
        return S.practiceCellLabel(index, value: value, found: practice.found.contains(index))
    }

    /// The status line under the board (iOS `PracticeBoardView.status`): start, wrong tap, partly found, done.
    static func status(_ practice: LessonPractice) -> String {
        if practice.isDone {
            return S.practiceDone
        }
        if practice.lastMiss != nil {
            return S.practiceWrong
        }
        if practice.found.isEmpty {
            return S.practiceStart
        }
        return S.practicePartial(practice.remaining)
    }

    /// What the board draws (iOS `PracticeBoardView.scene`, ported unchanged): the board before the step without the
    /// answer; 区块 / X翼 / 每组都有的数 show the digit's candidates in the accent colour, 数对 every empty cell's
    /// candidates, 两个笼子抢数 the candidates of its two outlined cages, 唯余 and the other killer goals digits only.
    /// Found cells: target fill; the last wrong tap: wrong fill.
    static func scene(_ practice: LessonPractice, puzzle: Puzzle) -> ExplainScene {
        let board: BoardSnapshot = practice.board
        let givens: [Bool] = BoardFigures.givenFlags(puzzle)
        var scene: ExplainScene = ExplainScene.plain(values: board.values, givens: givens, wrong: [], wrongValues: [])
        let bit: UInt16 = Board.bit(practice.digit)
        var clashCells: Set<Int> = []
        for k in practice.outlined where k >= 0 && k < puzzle.cages.count {
            clashCells.formUnion(puzzle.cages[k].cells)
        }
        for i in 0..<min(81, scene.cells.count) where i < board.values.count && board.values[i] == 0 {
            let candidates: UInt16 = i < board.candidates.count ? board.candidates[i] : 0
            switch practice.goal {
            case .nakedSingle:
                break
            case .nakedPairRow:
                scene.cells[i].candidates = candidates
            case .pointingLine, .xWingRows:
                if candidates & bit != 0 {
                    scene.cells[i].candidates = bit
                    scene.cells[i].kept = bit
                }
            case .innieCell, .cageEliminations, .pairCells:
                break
            case .cageLockCells:
                if candidates & bit != 0 {
                    scene.cells[i].candidates = bit
                    scene.cells[i].kept = bit
                }
            case .cageClashCells:
                if clashCells.contains(i) {
                    scene.cells[i].candidates = candidates
                }
            }
        }
        scene.outlined = practice.outlined
        if practice.goal == LessonPracticeGoal.cageClashCells {
            scene.splitClashOutlines()
        }
        for c in practice.found where c >= 0 && c < scene.cells.count {
            scene.cells[c].fill = ExplainFill.target
        }
        if let miss = practice.lastMiss, miss >= 0, miss < scene.cells.count {
            scene.cells[miss].fill = ExplainFill.wrong
        }
        scene.spoken = practice.found.sorted()
        return scene
    }
}

/// The 60 pt row under a practice board or the mini board (§4.3): the status line and 「重来」 (`S.miniReset`). A
/// changed status is announced to VoiceOver (`AccessibilityNotification.Announcement`).
struct VisionLessonStatusRow: View {
    let status: String
    let done: Bool
    /// `practice_status` / `mini_status`.
    let statusIdentifier: String
    /// `practice_reset` / `mini_reset`.
    let resetIdentifier: String
    let reset: () -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: status)
                .font(.title3)
                .foregroundStyle(done ? Color.accentColor : Color.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: Alignment.leading)
                .accessibilityLabel(status)
                .accessibilityIdentifier(statusIdentifier)
            Button(action: reset) {
                Text(verbatim: S.miniReset)
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .accessibilityLabel(S.miniReset)
            .accessibilityIdentifier(resetIdentifier)
        }
        .onChange(of: status) { (_: String, now: String) in
            VisionLearnAnnouncer.announce(now, voiceOver: voiceOver)
        }
    }
}

/// Spoken status changes of the lesson exercises (iOS `MiniExerciseView.announce`, without UIKit).
enum VisionLearnAnnouncer {
    @MainActor
    static func announce(_ text: String, voiceOver: Bool) {
        guard voiceOver, !text.isEmpty else { return }
        AccessibilityNotification.Announcement(text).post()
    }
}
