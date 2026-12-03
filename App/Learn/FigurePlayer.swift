import SwiftUI
import SudokuCore

/// A lesson figure (PLAN-e4 §9.1, E4b part): the stages of a board figure drawn by `ExplainBoardView`.
/// - Frozen path (Reduce Motion, or any `-uitest` run): the final stage at once; a tap steps to the next stage
///   (after the last: the first again).
/// - Timed path: the stages step on their own, one every `stepSeconds`, ending on the final stage; a tap replays.
///   (E4c adds the drawn, time-driven path.)
/// One accessibility element `lesson_figure`; its value is the stage shown, "2/3". The owner gives each card (and
/// each demo step) its own identity with `.id`, so the state starts afresh.
struct FigurePlayer: View {
    let stages: [ExplainScene]
    let side: CGFloat
    let frozen: Bool

    @State private var stageIndex: Int
    /// +1 per tap on the timed path: restarts the stepping task.
    @State private var replays: Int = 0

    static let stepSeconds: Double = 1.1

    init(stages: [ExplainScene], side: CGFloat, frozen: Bool) {
        self.stages = stages
        self.side = side
        self.frozen = frozen
        let last: Int = max(0, stages.count - 1)
        _stageIndex = State(initialValue: frozen ? last : 0)
    }

    private var shownIndex: Int {
        return min(max(stageIndex, 0), max(0, stages.count - 1))
    }

    var body: some View {
        board
            .contentShape(Rectangle())
            .onTapGesture {
                tapped()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(S.lessonFigureStage(shownIndex + 1, of: max(1, stages.count)))
            .accessibilityAddTraits(AccessibilityTraits.isButton)
            .accessibilityIdentifier("lesson_figure")
            .task(id: replays) {
                await play()
            }
    }

    @ViewBuilder
    private var board: some View {
        if stages.isEmpty {
            BoardPlaceholder(boardSide: side)
        } else {
            ExplainBoardView(scene: stages[shownIndex], cages: [], cageOf: [], isKiller: false, boardSide: side)
        }
    }

    private var label: String {
        guard !stages.isEmpty else { return S.lessonFigure }
        let spoken: [Int] = stages[shownIndex].spoken
        if spoken.isEmpty {
            return S.lessonFigure
        }
        return S.explainBoardLabel(spoken)
    }

    private func tapped() {
        guard stages.count > 1 else { return }
        if frozen {
            stageIndex = (shownIndex + 1) % stages.count
        } else {
            replays += 1
        }
    }

    /// Timed path: from the first stage, one step every `stepSeconds`, to the last. Cancelled with the view.
    private func play() async {
        let last: Int = stages.count - 1
        if frozen || last <= 0 {
            return
        }
        stageIndex = 0
        while stageIndex < last {
            try? await Task.sleep(for: .seconds(FigurePlayer.stepSeconds))
            if Task.isCancelled { return }
            stageIndex += 1
        }
    }
}
