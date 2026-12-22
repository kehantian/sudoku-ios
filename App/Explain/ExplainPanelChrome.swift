import SwiftUI
import UIKit

/// One key of the explain panel's key row (✕ ◀ ▶ ⏭ ✓ in Classic and Killer).
struct ExplainPanelKey: Identifiable {
    let icon: String
    let label: String
    /// Accessibility identifier; also the key's identity in the row.
    let identifier: String
    var isEnabled: Bool = true
    /// Whether the action is a step change that cross-fades (`ExplainPanelChrome.perform`); ✕ is not.
    var animated: Bool = true
    let action: () -> Void

    var id: String {
        return identifier
    }
}

/// The header's 「从头讲 / 从当前讲」 toggle (`explain_restart`). `toCurrent` is true while the cards are told from
/// the givens, so the button leads back to the current board.
struct ExplainPanelSource {
    let toCurrent: Bool
    let toggle: () -> Void
}

/// Shared layout of the explain panel (minefield M7b; PLAN-teach §3.7, D11), moved unchanged out of `ExplainPanel`:
/// it takes the frame of the action bar + number pad. Title row (technique name, the 「教学 ›」 chip since teach E4b,
/// 「从头讲」, counter), one sentence (a spinner once the trace takes longer than 0.3 s; until then nothing new shows and
/// the title does not flip, polish P6, B1), a chip row, then the keys. Only the
/// existing `glassCard` / `glassKey` wrappers. Since teach E4a the compact arrangement has a fixed height of its own
/// (`compactHeight`, at most the slot): 3 sentence lines at scale ≥ 0.85 (4 outside Chinese, APP-7) and a chip row.
///
/// The game supplies the values: `ExplainPanel` (Classic and Killer) passes what it showed before the extraction;
/// the Minefield panel will pass its own title, sentence, keys and, optionally, `source`.
struct ExplainPanelChrome<CardID: Hashable, Chips: View>: View {
    let width: CGFloat
    let height: CGFloat
    let keyHeight: CGFloat
    let keyCornerRadius: CGFloat

    let title: String
    let isLoading: Bool
    let sentence: String
    let spokenSentence: String
    /// Identity of the shown card: the sentence cross-fades and the card is announced when it changes.
    let cardID: CardID
    /// 「教学 ›」 action; nil hides the chip.
    let lesson: (() -> Void)?
    /// 「从头讲 / 从当前讲」; nil hides the button.
    let source: ExplainPanelSource?
    let counter: (ordinal: Int, count: Int)?
    let keys: [ExplainPanelKey]
    /// Whether `chips` shows something on this card (the wide arrangement then gives the sentence 2 lines, not 3).
    let hasChips: Bool
    /// True (Classic, Killer): the compact arrangement reserves the chip row on every card. False: no chip row
    /// there, and the sentence gets one more line; the panel's height and the keys' position are the same.
    let reservesChipRow: Bool
    /// The model's once-per-card claim (APP-19 re-review R1).
    let claimAnnouncement: () -> Bool
    /// The chip row for the given available width.
    let chips: (CGFloat) -> Chips

    init(width: CGFloat, height: CGFloat, keyHeight: CGFloat, keyCornerRadius: CGFloat, title: String,
         isLoading: Bool, sentence: String, spokenSentence: String, cardID: CardID, lesson: (() -> Void)?,
         source: ExplainPanelSource?, counter: (ordinal: Int, count: Int)?, keys: [ExplainPanelKey],
         hasChips: Bool, reservesChipRow: Bool, claimAnnouncement: @escaping () -> Bool,
         @ViewBuilder chips: @escaping (CGFloat) -> Chips) {
        self.width = width
        self.height = height
        self.keyHeight = keyHeight
        self.keyCornerRadius = keyCornerRadius
        self.title = title
        self.isLoading = isLoading
        self.sentence = sentence
        self.spokenSentence = spokenSentence
        self.cardID = cardID
        self.lesson = lesson
        self.source = source
        self.counter = counter
        self.keys = keys
        self.hasChips = hasChips
        self.reservesChipRow = reservesChipRow
        self.claimAnnouncement = claimAnnouncement
        self.chips = chips
    }

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The trace has taken longer than `QuietProgress.delay`: the spinner and 「讲解」 as the title show.
    @State private var showsProgress: Bool = false
    /// The title of the last card shown, kept while the next trace loads quietly; nil = none yet (just opened).
    @State private var heldTitle: String? = nil

    private let inset: CGFloat = 14
    private let keySpacing: CGFloat = 8
    /// Gap between the rows of the compact arrangement.
    private let rowSpacing: CGFloat = 8

    /// One sentence line and the chip row (option F, PLAN-e4 §5.2); both grow with Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var lineHeight: CGFloat = 22
    @ScaledMetric(relativeTo: .subheadline) private var chipRowHeight: CGFloat = 26

    /// iPad portrait: text left, keys right.
    private var isWide: Bool {
        return width >= 560
    }

    private var keyCount: Int {
        return keys.count
    }

    /// Sentence lines of the compact arrangement (APP-7, PLAN-app7 §9.2): 3 in Chinese (zh-Hans layout
    /// unchanged), 4 otherwise. English sentences are worded to fit 3 lines at scale 0.85 on the iPhone 17e (KT Q4);
    /// the fourth line lets them stay at full size.
    private var compactLines: Int {
        return L10n.isChinese ? 3 : 4
    }

    /// Fixed height of the compact arrangement (teach E4a, option F): insets, title row, the sentence lines, the chip
    /// row (always counted, so the keys sit at the same height on every step and in every game), the keys, and the
    /// four row gaps (the Spacer is a child too). From large Dynamic Type sizes on, `min` gives the whole slot.
    private var compactHeight: CGFloat {
        let gaps: CGFloat = 4 * rowSpacing
        let sentenceHeight: CGFloat = CGFloat(compactLines) * lineHeight
        return 2 * inset + 28 + sentenceHeight + chipRowHeight + keyHeight + gaps
    }

    /// The panel's height: the whole slot in the wide arrangement (iPad portrait, where a shorter panel would move
    /// the centred board), else at most `compactHeight`.
    private var panelHeight: CGFloat {
        return isWide ? height : min(height, compactHeight)
    }

    /// Width of the key row in the wide arrangement.
    private var wideKeysWidth: CGFloat {
        let key: CGFloat = max(56, min(72, keyHeight * 1.15))
        return CGFloat(keyCount) * key + CGFloat(keyCount - 1) * keySpacing
    }

    var body: some View {
        content
            .padding(inset)
            .frame(width: width, height: panelHeight, alignment: Alignment.topLeading)
            .glassCard(cornerRadius: 24)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("explain_panel")
            .quietProgress(active: isLoading, visible: $showsProgress)
            .onChange(of: loadedTitle, initial: true) { _, loaded in
                if let text = loaded {
                    heldTitle = text
                }
            }
            .onAppear {
                // APP-18 review N1: the idle hint's tap mounts the panel already loaded at card 0, so neither change
                // below fires; announce that opening card here.
                announceIfNew()
            }
            .onChange(of: cardID) { _, _ in
                announceIfNew()
            }
            .onChange(of: isLoading) { _, _ in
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
                    sentenceView(lines: hasChips ? 2 : 3)
                    chips(width - 2 * inset - wideKeysWidth - 16)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment.topLeading)
                keyRow
                    .frame(width: wideKeysWidth)
            }
        } else {
            VStack(alignment: .leading, spacing: rowSpacing) {
                header
                if reservesChipRow {
                    sentenceView(lines: compactLines)
                    Color.clear
                        .frame(height: chipRowHeight)
                        .overlay(alignment: .leading) {
                            chips(width - 2 * inset)
                        }
                } else {
                    sentenceView(lines: compactLines + 1)
                }
                Spacer(minLength: 0)
                keyRow
            }
        }
    }

    // MARK: - Quiet progress (polish P6, B1)

    /// The title of a loaded card; nil while a trace loads.
    private var loadedTitle: String? {
        return isLoading ? nil : title
    }

    private var progressAnimation: Animation? {
        return ChromeMotion.animation(BoardMotion.isOn(reduceMotion: reduceMotion, config: app.config))
    }

    // MARK: - Title row

    private var header: some View {
        let shown: QuietTitle = QuietProgress.title(title, held: heldTitle, loading: isLoading, visible: showsProgress)
        return HStack(alignment: .center, spacing: 8) {
            Text(verbatim: shown.text)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .opacity(shown.isShown ? 1 : 0)
                .animation(progressAnimation, value: showsProgress)
                .accessibilityHidden(!shown.isShown)
                .accessibilityIdentifier("explain_title")
            lessonChip
            Spacer(minLength: 4)
            sourceButton
            counterLabel
        }
        .frame(height: 28)
    }

    /// 「教学 ›」 (teach E4b, PLAN-e4 §8.1): only when a lesson lists the current step's technique. An accent capsule at
    /// 15 % like the combination chips (no glass); opens the lesson sheet and pauses the clock.
    @ViewBuilder
    private var lessonChip: some View {
        if let lesson {
            Button {
                lesson()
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
            .accessibilityLabel(S.explainLessonLabel(title))
            .accessibilityIdentifier("explain_lesson")
        }
    }

    @ViewBuilder
    private var sourceButton: some View {
        if let source {
            Button {
                perform {
                    source.toggle()
                }
            } label: {
                Image(systemName: source.toCurrent ? "forward.end" : "backward.end")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .frame(width: 36, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
            .opacity(isLoading && showsProgress ? 0.4 : 1)
            .animation(progressAnimation, value: showsProgress)
            .accessibilityLabel(source.toCurrent ? S.explainFromCurrent : S.explainFromStart)
            .accessibilityIdentifier("explain_restart")
        }
    }

    @ViewBuilder
    private var counterLabel: some View {
        if !isLoading, let value = counter {
            Text(verbatim: S.explainCounter(value.ordinal, of: value.count))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel(S.explainCounterSpoken(value.ordinal, of: value.count))
                .accessibilityIdentifier("explain_counter")
        }
    }

    // MARK: - Sentence

    @ViewBuilder
    private func sentenceView(lines: Int) -> some View {
        if isLoading {
            // In its place from the start, unseen for the quiet time, so nothing moves when it fades in.
            HStack(spacing: 8) {
                ProgressView()
                Text(verbatim: S.explainLoading)
                    .font(.body)
                    .foregroundStyle(Color.secondary)
            }
            .opacity(showsProgress ? 1 : 0)
            .animation(progressAnimation, value: showsProgress)
            .accessibilityElement(children: .combine)
            .accessibilityHidden(!showsProgress)
            .accessibilityIdentifier("explain_loading")
        } else {
            Text(verbatim: sentence)
                .font(.body)
                .lineLimit(lines)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: Alignment.leading)
                .id(cardID)
                .transition(.opacity)
                .accessibilityLabel(spokenSentence)
                .accessibilityIdentifier("explain_text")
        }
    }

    // MARK: - Keys

    private var keyRow: some View {
        GlassGroup(spacing: keySpacing) {
            HStack(spacing: keySpacing) {
                ForEach(keys) { (key: ExplainPanelKey) in
                    ActionButton(icon: key.icon, label: key.label, identifier: key.identifier, selected: false,
                                 height: keyHeight, cornerRadius: keyCornerRadius) {
                        if key.animated {
                            perform(key.action)
                        } else {
                            key.action()
                        }
                    }
                    .disabled(!key.isEnabled)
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
        if claimAnnouncement() {
            announce()
        }
    }

    /// VoiceOver: read the new card.
    private func announce() {
        guard UIAccessibility.isVoiceOverRunning, !isLoading else { return }
        let text: String = S.explainAnnouncement(title: title, sentence: spokenSentence)
        UIAccessibility.post(notification: UIAccessibility.Notification.announcement, argument: text)
    }
}
