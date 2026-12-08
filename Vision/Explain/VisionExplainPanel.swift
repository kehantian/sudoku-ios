import SwiftUI
import SudokuCore

/// The 讲解 ornament (learn-infinite plan v2 §4.4, slice S6, KT decision D-L7): a 360 × 440 glass panel on the board
/// window's trailing edge while 讲解 is open. Title row (the card's title, iOS's own 「从头讲」 / 「从当前讲」 source
/// control and ✕), the step sentence in `.title3` (scrolling), the killer combination chips (never on classic
/// boards), then ‹ 「k/N」 › ⏭, and 「教学 ›」 (only when the card has a lesson) beside 「填入」. While the trace loads it
/// shows `ProgressView` and 「正在分析…」. Every text is a shared `S.explain*` helper; every action goes through the
/// session (`VisionGameSession`), which also freezes the panel while the lesson sheet is presented (§3.3.2).
///
/// VoiceOver: each card is announced once (`ExplainModel.claimAnnouncement`, as on iOS) with
/// `AccessibilityNotification.Announcement`.
struct VisionExplainPanel: View {
    let session: VisionGameSession
    let game: GameModel
    let explain: ExplainModel
    /// 「教学 ›」: the board opens the lesson sheet with its owner token.
    let onLesson: () -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver: Bool

    /// §4.4 measures.
    static let width: CGFloat = 360
    static let height: CGFloat = 440
    static let keySide: CGFloat = 60
    static let padding: CGFloat = 24

    var body: some View {
        // The lesson sheet is up: every Explain control waits (the session guards them as well).
        let frozen: Bool = session.lessonPresentation != nil
        VStack(alignment: .leading, spacing: 14) {
            header(frozen: frozen)
            sentence
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment.topLeading)
            chipRow
            stepRow(frozen: frozen)
            actionRow(frozen: frozen)
        }
        .padding(VisionExplainPanel.padding)
        .frame(width: VisionExplainPanel.width, height: VisionExplainPanel.height, alignment: Alignment.topLeading)
        .glassBackgroundEffect()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("explain_panel")
        .onAppear {
            announceIfNew()
        }
        .onChange(of: explain.position) { _, _ in
            announceIfNew()
        }
        .onChange(of: explain.isLoading) { _, _ in
            announceIfNew()
        }
    }

    // MARK: - Rows

    private func header(frozen: Bool) -> some View {
        let toCurrent: Bool = explain.fromGivens
        return HStack(alignment: .center, spacing: 10) {
            Text(verbatim: explain.title)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("explain_title")
            Spacer(minLength: 4)
            Button {
                session.explainToggleSource()
            } label: {
                Label(toCurrent ? S.explainFromCurrent : S.explainFromStart,
                      systemImage: toCurrent ? "forward.end" : "backward.end")
                    .labelStyle(.iconOnly)
            }
            .disabled(frozen || explain.isLoading)
            .accessibilityIdentifier("explain_restart")
            Button {
                session.closeExplain()
            } label: {
                Label(S.explainClose, systemImage: "xmark")
                    .labelStyle(.iconOnly)
            }
            .disabled(frozen)
            .accessibilityIdentifier("explain_close")
        }
    }

    @ViewBuilder
    private var sentence: some View {
        if explain.isLoading {
            HStack(spacing: 12) {
                ProgressView()
                Text(verbatim: S.explainLoading)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("explain_loading")
        } else {
            ScrollView {
                Text(verbatim: explain.sentence)
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: Alignment.leading)
                    .accessibilityLabel(explain.spokenSentence)
                    .accessibilityIdentifier("explain_text")
            }
        }
    }

    /// The combination chips of a killer step; empty (and not drawn) on classic boards.
    @ViewBuilder
    private var chipRow: some View {
        let combos: [UInt16] = explain.isLoading ? [] : explain.chips
        if !combos.isEmpty {
            let shown: Int = min(combos.count, 5)
            HStack(spacing: 6) {
                ForEach(0..<shown, id: \.self) { (k: Int) in
                    VisionExplainPanel.chip(S.explainComboChip(combos[k]))
                }
                if shown < combos.count {
                    VisionExplainPanel.chip("+" + String(combos.count - shown))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(S.explainComboList(combos))
            .accessibilityIdentifier("explain_chips")
        }
    }

    private static func chip(_ text: String) -> some View {
        return Text(verbatim: text)
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.accentColor)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background {
                Capsule().fill(Color.accentColor.opacity(0.18))
            }
    }

    /// ‹ 「k/N」 › ⏭, 60 pt each.
    private func stepRow(frozen: Bool) -> some View {
        HStack(spacing: 8) {
            key(S.explainPrev, systemImage: "chevron.left", identifier: "explain_prev",
                disabled: frozen || !explain.canGoBack) {
                session.explainGoBack()
            }
            counter
                .frame(minWidth: 56)
            key(S.explainNext, systemImage: "chevron.right", identifier: "explain_next",
                disabled: frozen || !explain.canGoForward) {
                session.explainGoForward()
            }
            Spacer(minLength: 0)
            key(S.explainNextDigit, systemImage: "forward.end", identifier: "explain_next_digit",
                disabled: frozen || explain.nextChapterCardIndex == nil) {
                session.explainNextDigit()
            }
        }
    }

    @ViewBuilder
    private var counter: some View {
        if !explain.isLoading, let value = explain.counter {
            Text(verbatim: S.explainCounter(value.ordinal, of: value.count))
                .font(.title3.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel(S.explainCounterSpoken(value.ordinal, of: value.count))
                .accessibilityIdentifier("explain_counter")
        } else {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityHidden(true)
        }
    }

    /// 「教学 ›」 (only when the card has a lesson) and 「填入」 (hidden when explaining from the givens, as on iOS).
    private func actionRow(frozen: Bool) -> some View {
        HStack(spacing: 12) {
            if explain.lessonEntry != nil {
                Button(action: onLesson) {
                    Text(verbatim: S.explainLessonChip)
                        .lineLimit(1)
                        .fixedSize()
                }
                .disabled(frozen)
                .accessibilityLabel(S.explainLessonLabel(explain.title))
                .accessibilityIdentifier("explain_lesson")
            }
            Spacer(minLength: 0)
            if !explain.fromGivens {
                Button {
                    session.explainApply()
                } label: {
                    Text(verbatim: S.explainApply)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .disabled(frozen || game.explainApplyCell == nil)
                .accessibilityIdentifier("explain_apply")
            }
        }
        .frame(minHeight: VisionExplainPanel.keySide)
    }

    private func key(_ label: String, systemImage: String, identifier: String, disabled: Bool,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .frame(width: VisionExplainPanel.keySide - 16, height: VisionExplainPanel.keySide - 16)
        }
        .buttonBorderShape(.circle)
        .frame(width: VisionExplainPanel.keySide, height: VisionExplainPanel.keySide)
        .disabled(disabled)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - VoiceOver

    /// Every card is announced once (the shared claim): on appearing, on a position change and when loading ends.
    private func announceIfNew() {
        guard explain.claimAnnouncement() else { return }
        guard voiceOver, !explain.isLoading else { return }
        let text: String = S.explainAnnouncement(title: explain.title, sentence: explain.spokenSentence)
        AccessibilityNotification.Announcement(text).post()
    }
}

/// What the board window watches to keep the session's Explain task in step (§3.3.1): the session, its Explain model
/// and trace key, and the board owner token.
struct VisionExplainObservation: Equatable {
    let session: ObjectIdentifier?
    let model: ObjectIdentifier?
    let loadKey: Int?
    let owner: UUID?

    @MainActor
    static func of(_ session: VisionGameSession?, owner: UUID?) -> VisionExplainObservation {
        let model: ExplainModel? = session?.game?.explain
        var sessionID: ObjectIdentifier? = nil
        if let live = session {
            sessionID = ObjectIdentifier(live)
        }
        var modelID: ObjectIdentifier? = nil
        if let open = model {
            modelID = ObjectIdentifier(open)
        }
        return VisionExplainObservation(session: sessionID, model: modelID, loadKey: model?.loadKey, owner: owner)
    }
}

/// The lesson sheet's actions, bound to one presentation (§3.3.3): its binding's nil setter, its `onDismiss` and its
/// ✕ all close through `VisionGameSession.dismissLesson` with the presentation identity and owner they captured, so a
/// delayed callback can never reach a newer presentation.
@MainActor
enum VisionLessonSheet {
    /// The sheet's content frame (the Learn window's default size).
    static let width: CGFloat = 960
    static let height: CGFloat = 760

    /// The presentation is the session's live one and the shared lesson is still open.
    static func isShown(_ session: VisionGameSession, _ presentation: VisionLessonPresentation) -> Bool {
        guard let live = session.lessonPresentation, live.id == presentation.id else { return false }
        return session.game?.explainLesson != nil
    }

    /// The sheet's item: the presentation's lesson while it is shown; setting nil dismisses this presentation only.
    static func binding(session: VisionGameSession, presentation: VisionLessonPresentation) -> Binding<LessonLink?> {
        return Binding<LessonLink?>(
            get: { () -> LessonLink? in
                return VisionLessonSheet.isShown(session, presentation) ? presentation.link : nil
            },
            set: { (value: LessonLink?) -> Void in
                if value == nil {
                    _ = VisionLessonSheet.close(session: session, presentation: presentation)
                }
            })
    }

    /// The one dismissal action (binding, `onDismiss`, ✕). True when it closed the lesson.
    @discardableResult
    static func close(session: VisionGameSession, presentation: VisionLessonPresentation) -> Bool {
        return session.dismissLesson(presentation.id, owner: presentation.owner)
    }
}

/// The board-hosted lesson sheet (§3.3.3, KT decision D-L9): an invisible view, keyed by the presentation's identity,
/// that presents the lesson in its own `NavigationStack` (960 × 760) with a ✕ (`lesson_close`).
struct VisionLessonSheetHost: View {
    let session: VisionGameSession
    let presentation: VisionLessonPresentation
    let app: AppModel
    let sessions: VisionSessionStore

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .sheet(item: VisionLessonSheet.binding(session: session, presentation: presentation), onDismiss: {
                _ = VisionLessonSheet.close(session: session, presentation: presentation)
            }, content: { (link: LessonLink) in
                NavigationStack {
                    VisionLessonView(link: link)
                        .toolbar {
                            ToolbarItem(placement: ToolbarItemPlacement.cancellationAction) {
                                Button {
                                    _ = VisionLessonSheet.close(session: session, presentation: presentation)
                                } label: {
                                    Label(S.explainClose, systemImage: "xmark")
                                        .labelStyle(.iconOnly)
                                }
                                .accessibilityIdentifier("lesson_close")
                            }
                        }
                }
                .frame(width: VisionLessonSheet.width, height: VisionLessonSheet.height)
                .environment(app)
                .environment(sessions)
            })
    }
}
