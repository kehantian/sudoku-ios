import SwiftUI
import SudokuCore

// The transitions of 讲解 (polish P7, B5): opening, stepping and closing.
//
// - The board slot is a stage of layers. A new scene fades in over the old one, which stays opaque below it until the
//   fade has ended (the layering of `BoardAnimationView`), so what both scenes draw never flickers and only the
//   spotlight seems to move.
// - The panel and the keys change places in the same 0.22 s: the panel's glass materialises while the keys fade.
// - What is on its way out takes no touches and is not in the accessibility tree from the first frame on.

/// Timing of the 讲解 transitions. `on` is `BoardMotion.isOn`; off, everything is in its end state at once.
enum ExplainMotion {
    static let duration: Double = 0.22

    static func animation(_ on: Bool) -> Animation? {
        return on ? Animation.easeInOut(duration: duration) : nil
    }

    /// Panel, keys and sentence come and go in place.
    @MainActor
    static func transition(_ on: Bool) -> AnyTransition {
        return on ? AnyTransition(ExplainSwap()) : AnyTransition.identity
    }
}

/// A plain fade whose outgoing view is already gone for touches and for accessibility (VoiceOver, UI tests).
struct ExplainSwap: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .allowsHitTesting(phase != TransitionPhase.didDisappear)
            .accessibilityHidden(phase == TransitionPhase.didDisappear)
    }
}

/// What the board slot of a game screen shows.
enum ExplainStageBoard: Equatable {
    /// The game's own board, drawn from the live model.
    case game
    /// A card of 讲解 in Classic and Killer.
    case explain(ExplainScene)
    /// A card of 讲解 in Minefield; `hinted`: the 81 flags of `MineExplainBoardView.hinted` when it was shown.
    case mineExplain(MineExplainScene, hinted: [Bool])

    /// The board `model` shows now: the game's, or the scene of the open card. Equal for as long as neither 讲解 nor its
    /// card changes, so moves in the game and redraws of a card start no fade.
    @MainActor
    static func shown(by model: GameModel) -> ExplainStageBoard {
        if let current = model.explain {
            return ExplainStageBoard.explain(current.scene(cages: model.state.puzzle.cages))
        }
        if let mine = model.mineExplain {
            let hinted: [Bool] = model.state.cells.map { (cell: CellState) -> Bool in cell.isHinted }
            return ExplainStageBoard.mineExplain(mine.scene, hinted: hinted)
        }
        return ExplainStageBoard.game
    }
}

/// The layers of the board slot, a pure value. At rest there is one, opaque. A new board comes in as the top layer at
/// opacity 0 (`show`), fades in (`advance`), and when it is opaque everything below it goes (`settle`). A step during a
/// fade only adds a layer: the fades below run on, so nothing jumps.
struct ExplainStage: Equatable {
    struct Layer: Equatable, Identifiable {
        let id: Int
        let board: ExplainStageBoard
        /// Opacity of the 9 × 9 board, 0...1. The minefield rails do not follow it (`stageRail`).
        fileprivate(set) var opacity: Double
        /// The top layer, the board that is shown. The others are on their way out.
        fileprivate(set) var isCurrent: Bool
    }

    /// Bottom to top; never empty.
    private(set) var layers: [Layer]
    private var nextID: Int = 1

    init(_ board: ExplainStageBoard) {
        layers = [Layer(id: 0, board: board, opacity: 1, isCurrent: true)]
    }

    var current: Layer {
        return layers[layers.count - 1]
    }

    /// Makes `board` the current one. The result is the layer to fade in; nil = nothing to fade: the board is there
    /// already, or `motion` is off, and then it is the only layer at once, in the current layer's place.
    @discardableResult
    mutating func show(_ board: ExplainStageBoard, motion: Bool) -> Int? {
        guard motion else {
            layers = [Layer(id: current.id, board: board, opacity: 1, isCurrent: true)]
            return nil
        }
        if current.board == board {
            return nil
        }
        for k in layers.indices {
            layers[k].isCurrent = false
        }
        let id: Int = nextID
        nextID += 1
        layers.append(Layer(id: id, board: board, opacity: 0, isCurrent: true))
        return id
    }

    /// The stage as it is once `board` is shown, before its fade has begun.
    func showing(_ board: ExplainStageBoard, motion: Bool) -> ExplainStage {
        var next: ExplainStage = self
        next.show(board, motion: motion)
        return next
    }

    /// The fade of layer `id` has come to `progress` (0...1).
    mutating func advance(_ id: Int, to progress: Double) {
        guard let k = index(of: id) else { return }
        layers[k].opacity = min(max(progress, 0), 1)
    }

    /// The fade of layer `id` has ended: it is opaque and covers the layers below it, so they go. Nothing happens when
    /// a later fade has already removed it.
    mutating func settle(_ id: Int) {
        guard let k = index(of: id) else { return }
        layers[k].opacity = 1
        layers.removeFirst(k)
    }

    private func index(of id: Int) -> Int? {
        return layers.firstIndex { (layer: Layer) -> Bool in layer.id == id }
    }
}

/// Draws a stage. `content` draws one layer and applies its `opacity` to the board (not to the minefield rails). Only
/// the current layer can be touched or found by accessibility.
struct ExplainStageLayers<Content: View>: View {
    private let stage: ExplainStage
    private let content: (ExplainStage.Layer) -> Content

    init(stage: ExplainStage, @ViewBuilder content: @escaping (ExplainStage.Layer) -> Content) {
        self.stage = stage
        self.content = content
    }

    var body: some View {
        ZStack {
            ForEach(stage.layers) { (layer: ExplainStage.Layer) in
                content(layer)
                    .allowsHitTesting(layer.isCurrent)
                    .accessibilityHidden(!layer.isCurrent)
                    .transition(AnyTransition.identity)
            }
        }
    }
}

/// The board slot: shows `board`, and fades it in over what was there before when `motion` is on.
struct ExplainStageView<Content: View>: View {
    private let board: ExplainStageBoard
    private let motion: Bool
    private let content: (ExplainStage.Layer) -> Content

    @State private var stage: ExplainStage

    init(board: ExplainStageBoard, motion: Bool,
         @ViewBuilder content: @escaping (ExplainStage.Layer) -> Content) {
        self.board = board
        self.motion = motion
        self.content = content
        _stage = State(initialValue: ExplainStage(board))
    }

    var body: some View {
        // `showing`: `onChange` runs after this update, so a new board has its layer, still unseen, from the start.
        ExplainStageLayers(stage: stage.showing(board, motion: motion), content: content)
            .onChange(of: board) { _, new in
                show(new)
            }
    }

    private func show(_ new: ExplainStageBoard) {
        guard let id = stage.show(new, motion: motion), let fade = ExplainMotion.animation(motion) else { return }
        withAnimation(fade) {
            stage.advance(id, to: 1)
        } completion: {
            stage.settle(id)
        }
    }
}

extension View {
    /// A bead rail of a minefield board on the stage. The rails lie beside the opaque board, on the page, where two of
    /// them would show through each other. So only the current layer draws them, at full strength from its first frame:
    /// their emphasis switches at once (until P8).
    func stageRail(shown: Bool) -> some View {
        return self
            .opacity(shown ? 1 : 0)
            .animation(nil, value: shown)
    }
}
