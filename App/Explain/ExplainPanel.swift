import SwiftUI
import UIKit
import SudokuCore

/// Glass panel of explain mode (PLAN-teach §3.7, D11): it takes the frame of the action bar + number pad.
/// Title row (technique name, the 「教学 ›」 chip since teach E4b, 「从头讲」, counter), one sentence (spinner while
/// the trace is computed), killer combination chips, then the keys ✕ ◀ ▶ ⏭ ✓. Since APP-19 the counter counts the
/// steps of the current digit only and shows on step cards of chapters with two or more steps. Only the existing
/// `glassCard` / `glassKey` wrappers; chips are tinted fills. Since teach E4a the compact arrangement has a fixed height of its
/// own (`compactHeight`, at most the slot): 3 sentence lines at scale ≥ 0.85 (4 in English, APP-7) and a chip row
/// reserved in every game.
struct ExplainPanel: View {
    let model: GameModel
    let explain: ExplainModel
    let width: CGFloat
    let height: CGFloat
    let keyHeight: CGFloat
    let keyCornerRadius: CGFloat

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let inset: CGFloat = 14
    private static let keySpacing: CGFloat = 8
    /// Gap between the rows of the compact arrangement.
    private static let rowSpacing: CGFloat = 8

    /// One sentence line and the chip row (option F, PLAN-e4 §5.2); both grow with Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var lineHeight: CGFloat = 22
    @ScaledMetric(relativeTo: .subheadline) private var chipRowHeight: CGFloat = 26

    /// iPad portrait: text left, keys right.
    private var isWide: Bool {
        return width >= 560
    }

    private var keyCount: Int {
        return explain.fromGivens ? 4 : 5
    }

    /// Sentence lines of the compact arrangement (APP-7, PLAN-app7 §9.2): 3 in CJK languages (zh-Hans layout
    /// unchanged), 4 otherwise. English sentences are worded to fit 3 lines at scale 0.85 on the iPhone 17e (KT Q4);
    /// the fourth line lets them stay at full size.
    private var compactLines: Int {
        return L10n.isCJK ? 3 : 4
    }

    /// Fixed height of the compact arrangement (teach E4a, option F): insets, title row, the sentence lines, the chip
    /// row (always reserved, so the keys sit at the same height on every step and in every game), the keys, and the
    /// four row gaps (the Spacer is a child too). From large Dynamic Type sizes on, `min` gives the whole slot.
    private var compactHeight: CGFloat {
        let gaps: CGFloat = 4 * ExplainPanel.rowSpacing
        let sentenceHeight: CGFloat = CGFloat(compactLines) * lineHeight
        return 2 * ExplainPanel.inset + 28 + sentenceHeight + chipRowHeight + keyHeight + gaps
    }

    /// The panel's height: the whole slot in the wide arrangement (iPad portrait, where a shorter panel would move
    /// the centred board), else at most `compactHeight`.
    private var panelHeight: CGFloat {
        return isWide ? height : min(height, compactHeight)
    }

    /// Width of the key row in the wide arrangement.
    private var wideKeysWidth: CGFloat {
        let key: CGFloat = max(56, min(72, keyHeight * 1.15))
        return CGFloat(keyCount) * key + CGFloat(keyCount - 1) * ExplainPanel.keySpacing
    }

    var body: some View {
        content
            .padding(ExplainPanel.inset)
            .frame(width: width, height: panelHeight, alignment: Alignment.topLeading)
            .glassCard(cornerRadius: 24)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("explain_panel")
            .onAppear {
                // APP-18 review N1: the idle hint's tap mounts the panel already loaded at card 0, so neither change
                // below fires; announce that opening card here.
                announceIfNew()
            }
            .onChange(of: explain.position) { _, _ in
                announceIfNew()
            }
            .onChange(of: explain.isLoading) { _, _ in
                // APP-19: the opening card is card 0, so the position may not change on load; read it when it arrives.
                announceIfNew()
            }
    }

    @ViewBuilder
    private var content: some View {
        if isWide {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    header
                    sentence(lines: explain.chips.isEmpty ? 3 : 2)
                    chipRow(available: width - 2 * ExplainPanel.inset - wideKeysWidth - 16)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment.topLeading)
                keys
                    .frame(width: wideKeysWidth)
            }
        } else {
            VStack(alignment: .leading, spacing: ExplainPanel.rowSpacing) {
                header
                sentence(lines: compactLines)
                Color.clear
                    .frame(height: chipRowHeight)
                    .overlay(alignment: .leading) {
                        chipRow(available: width - 2 * ExplainPanel.inset)
                    }
                Spacer(minLength: 0)
                keys
            }
        }
    }

    // MARK: - Title row

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(verbatim: explain.title)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("explain_title")
            lessonChip
            Spacer(minLength: 4)
            restartButton
            counter
        }
        .frame(height: 28)
    }

    /// 「教学 ›」 (teach E4b, PLAN-e4 §8.1): only when a lesson lists the current step's technique. An accent capsule at
    /// 15 % like the combination chips (no glass); opens the lesson sheet and pauses the clock.
    @ViewBuilder
    private var lessonChip: some View {
        if explain.lessonEntry != nil {
            Button {
                model.openExplainLesson()
            } label: {
                Text(verbatim: S.explainLessonChip)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background {
                        Capsule().fill(Color.accentColor.opacity(0.15))
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(S.explainLessonLabel(explain.title))
            .accessibilityIdentifier("explain_lesson")
        }
    }

    private var restartButton: some View {
        let toCurrent: Bool = explain.fromGivens
        return Button {
            perform {
                model.toggleExplainSource()
            }
        } label: {
            Image(systemName: toCurrent ? "forward.end" : "backward.end")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.primary)
                .frame(width: 36, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(explain.isLoading)
        .opacity(explain.isLoading ? 0.4 : 1)
        .accessibilityLabel(toCurrent ? S.explainFromCurrent : S.explainFromStart)
        .accessibilityIdentifier("explain_restart")
    }

    @ViewBuilder
    private var counter: some View {
        if !explain.isLoading, let value = explain.counter {
            Text(verbatim: S.explainCounter(value.ordinal, of: value.count))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel(S.explainCounterSpoken(value.ordinal, of: value.count))
                .accessibilityIdentifier("explain_counter")
        }
    }

    // MARK: - Sentence and chips

    @ViewBuilder
    private func sentence(lines: Int) -> some View {
        if explain.isLoading {
            HStack(spacing: 8) {
                ProgressView()
                Text(verbatim: S.explainLoading)
                    .font(.body)
                    .foregroundStyle(Color.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("explain_loading")
        } else {
            Text(verbatim: explain.sentence)
                .font(.body)
                .lineLimit(lines)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: Alignment.leading)
                .id(explain.position)
                .transition(.opacity)
                .accessibilityLabel(explain.spokenSentence)
                .accessibilityIdentifier("explain_text")
        }
    }

    /// Chips that fit `available` points (estimated per digit), then "+n".
    @ViewBuilder
    private func chipRow(available: CGFloat) -> some View {
        let combos: [UInt16] = explain.chips
        if !combos.isEmpty {
            let shown: Int = ExplainPanel.fittingChips(combos, available: available)
            HStack(spacing: 6) {
                ForEach(0..<shown, id: \.self) { (k: Int) in
                    chip(S.explainComboChip(combos[k]))
                }
                if shown < combos.count {
                    chip("+" + String(combos.count - shown))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(S.explainComboList(combos))
            .accessibilityIdentifier("explain_chips")
        }
    }

    private func chip(_ text: String) -> some View {
        return Text(verbatim: text)
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.accentColor)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background {
                Capsule().fill(Color.accentColor.opacity(0.15))
            }
    }

    /// How many chips fit: about 9 pt per digit (chips are "568", no inner gap since teach E4a), 16 pt padding,
    /// 6 pt spacing, room for "+n".
    static func fittingChips(_ combos: [UInt16], available: CGFloat) -> Int {
        var used: CGFloat = 0
        var count: Int = 0
        let reserve: CGFloat = 40
        for (k, mask) in combos.enumerated() {
            let digits: CGFloat = CGFloat(mask.nonzeroBitCount)
            let w: CGFloat = 16 + digits * 9 + (k > 0 ? 6 : 0)
            let isLast: Bool = k == combos.count - 1
            if used + w + (isLast ? 0 : reserve) > available {
                break
            }
            used += w
            count += 1
        }
        return min(count, 8)
    }

    // MARK: - Keys

    private var keys: some View {
        GlassGroup(spacing: ExplainPanel.keySpacing) {
            HStack(spacing: ExplainPanel.keySpacing) {
                ActionButton(icon: "xmark", label: S.explainClose, identifier: "explain_close", selected: false,
                             height: keyHeight, cornerRadius: keyCornerRadius) {
                    model.closeExplain()
                }
                ActionButton(icon: "chevron.left", label: S.explainPrev, identifier: "explain_prev", selected: false,
                             height: keyHeight, cornerRadius: keyCornerRadius) {
                    perform { model.explainGoBack() }
                }
                .disabled(!explain.canGoBack)
                ActionButton(icon: "chevron.right", label: S.explainNext, identifier: "explain_next",
                             selected: false, height: keyHeight, cornerRadius: keyCornerRadius) {
                    perform { model.explainGoForward() }
                }
                .disabled(!explain.canGoForward)
                ActionButton(icon: "forward.end", label: S.explainNextDigit, identifier: "explain_next_digit",
                             selected: false, height: keyHeight, cornerRadius: keyCornerRadius) {
                    perform { model.explainNextDigit() }
                }
                .disabled(explain.nextChapterCardIndex == nil)
                if !explain.fromGivens {
                    ActionButton(icon: "checkmark", label: S.explainApply, identifier: "explain_apply",
                                 selected: false, height: keyHeight, cornerRadius: keyCornerRadius) {
                        perform { model.applyExplainedStep() }
                    }
                    .disabled(model.explainApplyCell == nil)
                }
            }
        }
    }

    // MARK: - Helpers

    /// Step changes cross-fade (0.15 s), except with Reduce Motion or in UI tests.
    private func perform(_ change: () -> Void) {
        if reduceMotion || app.config.isUITest {
            change()
        } else {
            withAnimation(Animation.easeInOut(duration: 0.15)) {
                change()
            }
        }
    }

    /// Every announcement goes through the model's claim, once per card identity (APP-19 re-review R1): a focused
    /// load that changes both the position and the loading state, or a rebuilt panel, cannot read the card twice.
    private func announceIfNew() {
        if explain.claimAnnouncement() {
            announce()
        }
    }

    /// VoiceOver: read the new card.
    private func announce() {
        guard UIAccessibility.isVoiceOverRunning, !explain.isLoading else { return }
        let text: String = S.explainAnnouncement(title: explain.title, sentence: explain.spokenSentence)
        UIAccessibility.post(notification: UIAccessibility.Notification.announcement, argument: text)
    }
}
