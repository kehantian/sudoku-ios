import Foundation
import SudokuCore

/// Minefield strings (plan §6.8, M6): board, controls, rails, custom sheet and accessibility. New keys are marked
/// `needs_review` in the catalog (zh-Hant and en drafts) until KT reviews them (K-M17). The mode name stays
/// `S.modeMinefield` (`mode.minefield`).
extension S {
    // MARK: - Controls (K-M15)

    /// 「雷」 key (tool pad).
    static var mineKeyMine: String { L10n.string("mine.key.mine", "雷") }
    /// 「安全」 key (tool pad).
    static var mineKeySafe: String { L10n.string("mine.key.safe", "安全") }
    /// 「连点」 key (action row, K-M4: off by default).
    static var mineKeyLatch: String { L10n.string("mine.key.latch", "连点") }
    /// Spoken value of the 「雷」 key: mines still to mark (9N minus the mine marks, at least 0).
    static func mineRemaining(_ n: Int) -> String {
        return L10n.string("mine.key.remaining", "还剩 %lld 颗", .int(n))
    }
    static func mineRemainingShort(_ n: Int) -> String {
        return L10n.string("mine.key.remainingShort", "剩 %lld", .int(n))
    }
    static var mineRestartConfirmMessage: String {
        return L10n.string("mine.restart.confirmMessage", "已做的标记和用时都会清空，无法撤销。")
    }
    /// ⋯ menu (K-M5): marks safe every cell the marks already prove safe.
    static var mineAutoSafe: String { L10n.string("mine.menu.autoSafe", "自动标安全") }
    /// The box count dial (tool pad) as one accessibility container.
    static var mineBoxCounter: String { L10n.string("mine.boxCounter", "宫计数") }

    // MARK: - Cells (plan §5.10)

    /// A clue cell's content: 「数字 2」.
    static func mineClue(_ n: Int) -> String {
        return L10n.string("mine.a11y.clue", "数字 %lld", .int(n))
    }
    static var mineUnknown: String { L10n.string("mine.a11y.unknown", "未定") }
    static var mineMarkMine: String { L10n.string("mine.a11y.mine", "雷") }
    static var mineMarkSafe: String { L10n.string("mine.a11y.safe", "安全") }
    static var mineHinted: String { L10n.string("mine.a11y.hinted", "提示") }

    /// VoiceOver custom actions of a cell (`MineCellAction`, M8c).
    static var mineActionMine: String { L10n.string("mine.a11y.action.mine", "标为雷") }
    static var mineActionSafe: String { L10n.string("mine.a11y.action.safe", "标为安全") }
    static var mineActionClear: String { L10n.string("mine.a11y.action.clear", "清除标记") }

    /// 「第3行第5列，数字 2」, 「…，未定」, 「…，雷」, 「…，安全」, with 「，提示」 for a hint's mark and 「，错误」 for a
    /// wrong mark (only while 错误提示 is on). Row and column are 1-based.
    static func mineCellLabel(row: Int, col: Int, kind: MineCellKind, hinted: Bool, isError: Bool) -> String {
        var parts: [String] = [L10n.string("a11y.cell", "第%1$lld行第%2$lld列", .int(row), .int(col))]
        switch kind {
        case .clue(let n):
            parts.append(mineClue(n))
        case .unknown:
            parts.append(mineUnknown)
        case .mine:
            parts.append(mineMarkMine)
        case .safe:
            parts.append(mineMarkSafe)
        }
        if hinted {
            parts.append(mineHinted)
        }
        if isError {
            parts.append(cellError)
        }
        return L10n.list(parts, .label)
    }

    // MARK: - Rails and the box dial (K-M6)

    /// 「第 3 行，已标 1 颗雷，共 2 颗」 (+ 「，超出」 when over the count while 错误提示 is on).
    static func mineRowLabel(_ row: Int, marked: Int, n: Int, over: Bool) -> String {
        let text: String = L10n.string("mine.a11y.row", "第 %1$lld 行，已标 %2$lld 颗雷，共 %3$lld 颗", .int(row),
                                       .int(marked), .int(n))
        return over ? L10n.list([text, mineOver], .label) : text
    }

    /// 「第 3 列，已标 1 颗雷，共 2 颗」.
    static func mineColumnLabel(_ col: Int, marked: Int, n: Int, over: Bool) -> String {
        let text: String = L10n.string("mine.a11y.column", "第 %1$lld 列，已标 %2$lld 颗雷，共 %3$lld 颗", .int(col),
                                       .int(marked), .int(n))
        return over ? L10n.list([text, mineOver], .label) : text
    }

    /// 「第 5 宫，已标 2 颗雷，共 2 颗」.
    static func mineBoxLabel(_ box: Int, marked: Int, n: Int, over: Bool) -> String {
        let text: String = L10n.string("mine.a11y.box", "第 %1$lld 宫，已标 %2$lld 颗雷，共 %3$lld 颗", .int(box),
                                       .int(marked), .int(n))
        return over ? L10n.list([text, mineOver], .label) : text
    }

    static var mineOver: String { L10n.string("mine.a11y.over", "超出") }

    // MARK: - Custom sheet (K-M12)

    /// Mines per row, column and box (1...3).
    static var customMines: String { L10n.string("custom.mines", "雷数") }
    /// Target clue count (the open cells).
    static var customMineClues: String { L10n.string("custom.mineClues", "线索数") }

    /// Technique names L1...L5 (plan §2.3), the custom sheet's highest-technique picker.
    static func mineTechnique(_ level: Int) -> String {
        switch level {
        case MineTechniqueLevel.saturation:
            return L10n.string("mine.technique.saturation", "饱和")
        case MineTechniqueLevel.subset:
            return L10n.string("mine.technique.subset", "包含")
        case MineTechniqueLevel.overlap:
            return L10n.string("mine.technique.overlap", "交叠")
        case MineTechniqueLevel.region:
            return L10n.string("mine.technique.region", "区域计数")
        default:
            return L10n.string("mine.technique.cases", "排查")
        }
    }
}
