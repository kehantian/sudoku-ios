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
    /// The key that fills in the answer (✓): filled in the deep accent while it is enabled (polish P7, A11).
    var isPrimary: Bool = false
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

/// Look of one key of the panel (polish P7, A11): a flat fill on the glass card, no glass of its own (no glass on
/// glass, the rule of the victory card's chips). ✓ is filled in the deep accent under a white symbol; while it has
/// nothing to fill in, it is a dimmed neutral key like the others.
struct ExplainKeyLook: Equatable {
    /// `Theme.prominentTint` and a white symbol, else `Theme.flatKeyFill` and a primary one.
    let isFilled: Bool
    /// The symbol at full strength, else at `Theme.disabledKeyContentOpacity`; the fill stays.
    let isEnabled: Bool

    static func make(primary: Bool, enabled: Bool) -> ExplainKeyLook {
        return ExplainKeyLook(isFilled: primary && enabled, isEnabled: enabled)
    }

    func fill(dark: Bool) -> Color {
        return isFilled ? Theme.prominentTint : Theme.flatKeyFill(dark: dark)
    }

    var ink: Color {
        return isFilled ? Color.white : Color.primary
    }

    var inkOpacity: Double {
        return Theme.keyContentOpacity(dimmed: !isEnabled)
    }
}

/// Draws an `ExplainKeyLook`. A style of its own, so nothing but the look says whether a key is enabled.
struct ExplainKeyStyle: ButtonStyle {
    let look: ExplainKeyLook
    let dark: Bool
    let height: CGFloat
    let cornerRadius: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(look.ink)
            .opacity(look.inkOpacity)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(look.fill(dark: dark))
            }
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// One key: the frame and symbol size of `ActionButton`, drawn flat.
struct ExplainKeyButton: View {
    let key: ExplainPanelKey
    let height: CGFloat
    let cornerRadius: CGFloat
    /// `BoardMotion.isOn`: a key whose card has just been loaded lights up in a fade.
    let motion: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    /// As in `ActionButton`: 20 pt at the iPhone bar height (52 pt), follows Dynamic Type and grows with taller keys.
    @ScaledMetric(relativeTo: .title3) private var baseIconSize: CGFloat = 20

    var body: some View {
        let look: ExplainKeyLook = ExplainKeyLook.make(primary: key.isPrimary, enabled: key.isEnabled)
        Button(action: action) {
            Image(systemName: key.icon)
                .font(.system(size: baseIconSize * max(1, height / 52), weight: .semibold))
        }
        .buttonStyle(ExplainKeyStyle(look: look, dark: colorScheme == ColorScheme.dark, height: height,
                                     cornerRadius: cornerRadius))
        .disabled(!key.isEnabled)
        .animation(ExplainMotion.animation(motion), value: look)
        .accessibilityLabel(key.label)
        .accessibilityIdentifier(key.identifier)
    }
}

/// Type of the panel's title and sentence. iPad: `.title3` for both (polish P7, A11), beside cells of about 100 pt. The
/// smallest size each may shrink to is the one of the iPhone type (13.6 and 14.4 pt at the default text size), and no
/// slot of the panel is narrower, so a text that fitted before still fits.
struct ExplainPanelType: Equatable {
    let title: Font
    let titleScale: CGFloat
    let sentence: Font
    let sentenceScale: CGFloat

    static let phone: ExplainPanelType = ExplainPanelType(
        title: Font.headline, titleScale: 0.8, sentence: Font.body, sentenceScale: 0.85)
    static let pad: ExplainPanelType = ExplainPanelType(
        title: Font.title3.weight(Font.Weight.semibold), titleScale: 0.68, sentence: Font.title3, sentenceScale: 0.72)
}

/// Shared layout of the explain panel (minefield M7b; PLAN-teach §3.7, D11), moved unchanged out of `ExplainPanel`:
/// it takes the frame of the action bar + number pad. Title row (technique name, the 「教学 ›」 chip since teach E4b,
/// 「从头讲」, counter), one sentence (a spinner once the trace takes longer than 0.3 s; until then nothing new shows and
/// the title does not flip, polish P6, B1), a chip row, then the keys. Since teach E4a the compact arrangement has a
/// fixed height of its own (`compactHeight`, at most the slot): 3 sentence lines at scale ≥ 0.85 (4 outside Chinese,
/// APP-7) and a chip row.
///
/// Polish P7 (A11): the card is the only glass (`glassCard`), the keys on it are flat (`ExplainKeyLook`). On iPad the
/// title and the sentence are larger (`ExplainPanelType`), and in portrait the title row spans the panel, so 「从头讲」
/// and the counter stand at its right edge.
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
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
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

    /// iPad portrait: the title row over the whole width, below it the text on the left and the keys on the right.
    private var isWide: Bool {
        return width >= 560
    }

    /// iPad, also for the narrow panel beside the board in landscape (narrower than the one of the largest iPhone, so
    /// its width cannot tell).
    private var panelType: ExplainPanelType {
        let pad: Bool = isWide || horizontalSizeClass == UserInterfaceSizeClass.regular
        return pad ? ExplainPanelType.pad : ExplainPanelType.phone
    }

    /// The panel may animate.
    private var motion: Bool {
        return BoardMotion.isOn(reduceMotion: reduceMotion, config: app.config)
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
            // A card that has just been loaded fades in together with its scene on the board.
            .animation(ExplainMotion.animation(motion), value: isLoading)
            .padding(inset)
            .frame(width: width, height: panelHeight, alignment: Alignment.topLeading)
            .glassCard(cornerRadius: 24)
            .glassMaterialize()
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
            VStack(alignment: .leading, spacing: 6) {
                header
                HStack(alignment: .bottom, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        sentenceView(lines: hasChips ? 2 : 3)
                        chips(width - 2 * inset - wideKeysWidth - 16)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment.topLeading)
                    keyRow
                        .frame(width: wideKeysWidth)
                }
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
        return ChromeMotion.animation(motion)
    }

    // MARK: - Title row

    private var header: some View {
        let shown: QuietTitle = QuietProgress.title(title, held: heldTitle, loading: isLoading, visible: showsProgress)
        return HStack(alignment: .center, spacing: 8) {
            Text(verbatim: shown.text)
                .font(panelType.title)
                .lineLimit(1)
                .minimumScaleFactor(panelType.titleScale)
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
            // A capsule: the radius is larger than half the chip's height at any text size.
            .zoomSource(ZoomSource.lesson, cornerRadius: 100)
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
                    .font(panelType.sentence)
                    .foregroundStyle(Color.secondary)
            }
            .opacity(showsProgress ? 1 : 0)
            .animation(progressAnimation, value: showsProgress)
            .accessibilityElement(children: .combine)
            .accessibilityHidden(!showsProgress)
            .accessibilityIdentifier("explain_loading")
            .transition(ExplainMotion.transition(motion))
        } else {
            Text(verbatim: sentence)
                .font(panelType.sentence)
                .lineLimit(lines)
                .minimumScaleFactor(panelType.sentenceScale)
                .frame(maxWidth: .infinity, alignment: Alignment.leading)
                .id(cardID)
                .transition(ExplainMotion.transition(motion))
                .accessibilityLabel(spokenSentence)
                .accessibilityIdentifier("explain_text")
        }
    }

    // MARK: - Keys

    private var keyRow: some View {
        HStack(spacing: keySpacing) {
            ForEach(keys) { (key: ExplainPanelKey) in
                ExplainKeyButton(key: key, height: keyHeight, cornerRadius: keyCornerRadius, motion: motion) {
                    if key.animated {
                        perform(key.action)
                    } else {
                        key.action()
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    /// Step changes cross-fade together with the scene on the board (`ExplainMotion`); at once when motion is off.
    private func perform(_ change: () -> Void) {
        guard let fade = ExplainMotion.animation(motion) else {
            change()
            return
        }
        withAnimation(fade) {
            change()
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
