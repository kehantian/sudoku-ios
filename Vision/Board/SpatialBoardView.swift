import SwiftUI
import SudokuCore

/// The layered board (PLAN-visionos §4.1, §4.3). Container-agnostic: it takes its metrics as input, draws in a
/// square of `metrics.sceneSide` and knows nothing about the scene hosting it. Layers, back to front:
/// L0 glass slab, L1 box plates with givens and notes, L2 peer wash, L3 entries, L4 selection, L5 notices,
/// L6 the digit ring, and the completion card at the modal depth.
struct SpatialBoardView: View {
    let session: VisionGameSession
    let metrics: VisionMetrics
    let highlightErrors: Bool
    let onNext: () -> Void
    let onBack: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion: Bool
    /// 「还有错误」 is on screen (§5.5).
    @State private var showsStillWrong: Bool = false
    /// The completion card may show: set a moment after the game finished, so the winning bead's commit animation
    /// plays first (`revealCompletion`). View state only; the shared `GameModel.showsCompletion` is not written.
    @State private var revealsCompletion: Bool = false

    var body: some View {
        let game: GameModel? = session.game
        let finished: Bool = game?.showsCompletion ?? false
        let completed: Bool = finished && revealsCompletion
        // 讲解 (S6, learn-infinite plan v2 §3.3.0): the explain scene, computed once per board update; nil = closed.
        let explainLooks: [VisionExplainCellLook]? = game.flatMap { (live: GameModel) -> [VisionExplainCellLook]? in
            VisionExplainCells.looks(for: live)
        }
        let explaining: Bool = explainLooks != nil
        ZStack(alignment: .topLeading) {
            // The transparent halo (§4.2). A pinch on empty space closes the ring (§5.3, V15).
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    session.closeRing()
                }
                .accessibilityHidden(true)

            Group {
                slab
                plates
                if let live = game {
                    cells(live, explain: explainLooks)
                }
            }
            .opacity(completed ? 0.45 : 1)

            if let live = game {
                if let commit = session.lastCommit, !reduceMotion, !completed, !explaining {
                    VisionCommitGhost(commit: commit, metrics: metrics)
                        .id(commit.serial)
                }
                // The bead ring is hidden while 讲解 is open (the session also keeps it closed).
                if let cell = session.ringCell, !completed, !explaining {
                    VisionRingView(game: live, session: session, cell: cell, metrics: metrics,
                                   reduceMotion: reduceMotion)
                        .transition(AnyTransition.opacity)
                }
                if showsStillWrong && !completed {
                    notice(S.stillWrong, showsProgress: false)
                        .accessibilityIdentifier("vision_board_still_wrong")
                }
                if completed {
                    centered {
                        VisionCompletionCard(game: live, onNext: onNext, onBack: onBack)
                    }
                    .offset(z: metrics.depth(metrics.zModal))
                    .transition(AnyTransition.opacity)
                }
            } else {
                notice(S.generating, showsProgress: true)
                    .accessibilityIdentifier("vision_board_generating")
            }
        }
        .frame(width: metrics.sceneSide, height: metrics.sceneSide, alignment: .topLeading)
        .animation(reduceMotion ? Animation.easeInOut(duration: 0.15)
                                : Animation.spring(duration: metrics.ringOpenSeconds),
                   value: session.ringCell != nil)
        .animation(Animation.easeInOut(duration: 0.3), value: completed)
        .task(id: game?.noticeToken ?? 0) {
            await showStillWrongNotice(token: game?.noticeToken ?? 0)
        }
        .task(id: finished) {
            await revealCompletion(finished)
        }
        .accessibilityIdentifier("vision_board")
    }

    // MARK: - L0, L1

    /// L0: the board's base plate, the only large glass surface.
    private var slab: some View {
        Color.clear
            .frame(width: metrics.slabSide, height: metrics.slabSide)
            .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: metrics.slabCornerRadius))
            .contentShape(Rectangle())
            .onTapGesture {
                session.closeRing()
            }
            .offset(x: metrics.halo, y: metrics.halo)
            .accessibilityHidden(true)
    }

    /// L1: nine 3 x 3 plates. The gutters between them and their step in depth mark the boxes.
    private var plates: some View {
        ForEach(0..<9, id: \.self) { (box: Int) in
            let origin: CGPoint = VisionRingGeometry.plateOrigin(box, metrics: metrics)
            RoundedRectangle(cornerRadius: metrics.plateCornerRadius)
                .fill(VisionPalette.plate)
                .frame(width: metrics.plateSide, height: metrics.plateSide)
                .offset(x: origin.x, y: origin.y)
                .offset(z: metrics.depth(metrics.zPlates))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// The 81 cells, on the plates. Each reads the shared model's `CellDisplay` (the iOS highlights exactly, §5.1).
    /// While 讲解 is open (`explain`, S6) each cell draws its look of the explain scene instead, and taps are ignored.
    private func cells(_ game: GameModel, explain: [VisionExplainCellLook]?) -> some View {
        let displays: [CellDisplay] = game.displays(highlightErrors: highlightErrors)
        let noteMode: Bool = game.noteMode
        let motionOff: Bool = reduceMotion
        return ForEach(displays, id: \.index) { (display: CellDisplay) in
            let origin: CGPoint = VisionRingGeometry.cellOrigin(display.index, metrics: metrics)
            let look: VisionExplainCellLook? = SpatialBoardView.look(explain, at: display.index)
            VisionCellView(display: display, metrics: metrics, noteMode: noteMode, reduceMotion: motionOff,
                           explain: look,
                           action: {
                               if look == nil {
                                   session.tapCell(display.index)
                               }
                           })
                .equatable()
                .frame(width: metrics.cellSide, height: metrics.cellSide)
                .offset(x: origin.x, y: origin.y)
                .offset(z: metrics.depth(metrics.zPlates))
        }
    }

    /// The explain look of cell `index` (nil while 讲解 is closed).
    static func look(_ looks: [VisionExplainCellLook]?, at index: Int) -> VisionExplainCellLook? {
        guard let list = looks, index >= 0, index < list.count else { return nil }
        return list[index]
    }

    // MARK: - L5

    /// A glass capsule floating over the board's centre (L5).
    private func notice(_ text: String, showsProgress: Bool) -> some View {
        centered {
            HStack(spacing: 14) {
                if showsProgress {
                    ProgressView()
                }
                Text(text)
                    .font(.title2)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
            .glassBackgroundEffect(in: Capsule())
        }
        .offset(z: metrics.depth(metrics.zNotices))
        .allowsHitTesting(false)
        .transition(AnyTransition.opacity)
    }

    /// `content` centred in the scene's square.
    private func centered<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(width: metrics.sceneSide, height: metrics.sceneSide, alignment: .center)
    }

    /// The game finished: the completion card appears after the commit animation when the winning digit came from
    /// a bead (§5.3), and at once otherwise (a hint, Reduce Motion, which has no commit animation).
    private func revealCompletion(_ finished: Bool) async {
        guard finished else {
            revealsCompletion = false
            return
        }
        if session.completedByBead && !reduceMotion {
            try? await Task.sleep(for: .seconds(metrics.commitSeconds))
            if Task.isCancelled {
                return
            }
        }
        revealsCompletion = true
    }

    /// The board is full but wrong while 「错误提示」 is off (`GameModel.noticeToken`): the capsule shows for 2.5 s
    /// and names no cell (§5.5). Token 0 is a game that never raised the notice.
    private func showStillWrongNotice(token: Int) async {
        guard token != 0 else {
            showsStillWrong = false
            return
        }
        showsStillWrong = true
        try? await Task.sleep(for: .seconds(metrics.noticeSeconds))
        if !Task.isCancelled {
            showsStillWrong = false
        }
    }
}

/// The commit animation (§5.3): a copy of the pinched bead travels from its slot into the cell, from the ring's
/// depth down to the entries' depth, and fades as the entry chip seats. Presentation only; it takes no input.
struct VisionCommitGhost: View {
    let commit: VisionCommit
    let metrics: VisionMetrics

    @State private var landed: Bool = false

    var body: some View {
        let start: CGPoint = VisionRingGeometry.slotCenter(VisionRingSlot.digit(commit.digit), cell: commit.cell,
                                                           metrics: metrics)
        let end: CGPoint = VisionRingGeometry.cellCenter(commit.cell, metrics: metrics)
        let point: CGPoint = landed ? end : start
        Text(verbatim: String(commit.digit))
            .font(.system(size: metrics.beadSize * 0.46, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.white)
            .frame(width: metrics.beadSize, height: metrics.beadSize)
            .background {
                Circle().fill(VisionPalette.accent.opacity(0.85))
            }
            .scaleEffect(landed ? 0.8 : 1)
            .opacity(landed ? 0 : 1)
            .offset(x: point.x - metrics.beadSize / 2, y: point.y - metrics.beadSize / 2)
            .offset(z: metrics.depth(landed ? metrics.zEntries : metrics.zRing))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                withAnimation(Animation.easeIn(duration: metrics.commitSeconds)) {
                    landed = true
                }
            }
    }
}

/// The slice's minimal completion card (§11), at the modal depth: 「恭喜完成」, the time, hints and mistakes, and
/// 「下一关」. Existing strings only.
struct VisionCompletionCard: View {
    let game: GameModel
    let onNext: () -> Void
    let onBack: () -> Void

    var body: some View {
        let seconds: Int = game.summary?.seconds ?? game.finalSeconds
        VStack(spacing: 22) {
            Text(S.completedTitle)
                .font(.extraLargeTitle)
            Text(S.timeLabel(TimeFormat.clock(seconds)))
                .font(.title)
                .monospacedDigit()
            HStack(spacing: 28) {
                Text(S.hintsLabel(game.summary?.hints ?? game.state.hintsUsed))
                Text(S.mistakesLabel(game.summary?.mistakes ?? game.state.mistakes))
            }
            .font(.title3)
            .foregroundStyle(.secondary)
            HStack(spacing: 20) {
                Button(action: onBack) {
                    Text(S.back)
                        .padding(.horizontal, 12)
                }
                .accessibilityIdentifier("vision_completion_back")
                Button(action: onNext) {
                    Text(game.isInfinite ? S.nextPuzzle : S.nextLevel)
                        .padding(.horizontal, 20)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("vision_completion_next")
            }
            .padding(.top, 8)
        }
        .padding(44)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 40))
        .accessibilityIdentifier("vision_completion_card")
    }
}
