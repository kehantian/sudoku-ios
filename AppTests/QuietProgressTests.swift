import XCTest
import SwiftUI
@testable import Sudoku

/// Polish P6 (B1, B2): an indicator shows only for work that takes longer than 0.3 s (`QuietProgress`), the panel title
/// does not flip before that, and the glass capsules over a board come and go in slots that are always there.
final class QuietProgressTests: XCTestCase {

    /// What one round of `QuietProgress.run` did: every sleep it asked for and every value it reported. Only used on the
    /// main actor; not isolated, as the scripted clock of `IdleHintTests`.
    private final class Recorder {
        var waits: [TimeInterval] = []
        var reports: [Bool] = []
        /// The reports made before the (first) sleep.
        var reportsBeforeTheWait: [Bool]? = nil

        /// The indicator is on screen now.
        var isVisible: Bool {
            return reports.last ?? false
        }

        func slept(_ wait: TimeInterval) {
            waits.append(wait)
            if reportsBeforeTheWait == nil {
                reportsBeforeTheWait = reports
            }
        }
    }

    // MARK: - The 0.3 s

    /// Hidden until the 0.3 s have passed, visible after them.
    @MainActor
    func testHiddenBeforeTheDelayVisibleAfterIt() async {
        XCTAssertEqual(QuietProgress.delay, 0.3, accuracy: 1e-12)
        let recorder: Recorder = Recorder()
        await QuietProgress.run(active: true, sleep: { (wait: TimeInterval) async -> Void in
            recorder.slept(wait)
        }, show: { (value: Bool) in
            recorder.reports.append(value)
        })
        XCTAssertEqual(recorder.waits, [QuietProgress.delay])
        XCTAssertEqual(recorder.reportsBeforeTheWait, [false], "hidden while the 0.3 s run")
        XCTAssertEqual(recorder.reports, [false, true])
        XCTAssertTrue(recorder.isVisible)
    }

    /// The work ends (or the screen goes away) within the 0.3 s: SwiftUI cancels the task, and nothing is ever shown.
    @MainActor
    func testCancelledDuringTheDelayStaysHidden() async {
        let recorder: Recorder = Recorder()
        let task = Task { @MainActor in
            await QuietProgress.run(active: true, sleep: { (wait: TimeInterval) async -> Void in
                recorder.slept(wait)
                // Far longer than any test: only the cancellation ends it.
                try? await Task.sleep(for: .seconds(600))
                return
            }, show: { (value: Bool) in
                recorder.reports.append(value)
            })
        }
        for _ in 0..<1_000 where recorder.waits.isEmpty {
            await Task.yield()
        }
        XCTAssertEqual(recorder.waits, [QuietProgress.delay], "the round did not start to wait")
        task.cancel()
        await task.value
        XCTAssertEqual(recorder.reports, [false])

        // The task of the finished work (`active` false): still nothing, and nothing to wait for.
        await QuietProgress.run(active: false, sleep: { (wait: TimeInterval) async -> Void in
            recorder.slept(wait)
        }, show: { (value: Bool) in
            recorder.reports.append(value)
        })
        XCTAssertEqual(recorder.waits.count, 1)
        XCTAssertEqual(recorder.reports, [false, false], "the indicator was never shown")
    }

    /// A round that was cancelled before it ran reports nothing: a newer one is responsible.
    @MainActor
    func testCancelledBeforeItRanReportsNothing() async {
        let recorder: Recorder = Recorder()
        let task = Task { @MainActor in
            await QuietProgress.run(active: true, sleep: { (wait: TimeInterval) async -> Void in
                recorder.slept(wait)
            }, show: { (value: Bool) in
                recorder.reports.append(value)
            })
        }
        // Still on the main actor, so the task cannot have started.
        task.cancel()
        await task.value
        XCTAssertEqual(recorder.waits, [])
        XCTAssertEqual(recorder.reports, [])
    }

    /// Slow work shows its indicator, the end of the work hides it, and the next work starts quiet again.
    @MainActor
    func testEveryPieceOfWorkStartsQuiet() async {
        let recorder: Recorder = Recorder()
        for active in [true, false, true] {
            recorder.reportsBeforeTheWait = nil
            await QuietProgress.run(active: active, sleep: { (wait: TimeInterval) async -> Void in
                recorder.slept(wait)
            }, show: { (value: Bool) in
                recorder.reports.append(value)
            })
            XCTAssertEqual(recorder.isVisible, active)
        }
        XCTAssertEqual(recorder.reports, [false, true, false, false, true])
        XCTAssertEqual(recorder.reportsBeforeTheWait?.last, false)
    }

    // MARK: - The panel title

    func testTitleDoesNotFlipInTheQuietTime() {
        // Just opened: the generic title keeps its place unseen, then fades in with the spinner.
        XCTAssertEqual(QuietProgress.title("讲解", held: nil, loading: true, visible: false),
                       QuietTitle(text: "讲解", isShown: false))
        XCTAssertEqual(QuietProgress.title("讲解", held: nil, loading: true, visible: true),
                       QuietTitle(text: "讲解", isShown: true))
        // 「从头讲」: the title of the card that was there stays.
        XCTAssertEqual(QuietProgress.title("讲解", held: "唯余", loading: true, visible: false),
                       QuietTitle(text: "唯余", isShown: true))
        XCTAssertEqual(QuietProgress.title("讲解", held: "唯余", loading: true, visible: true),
                       QuietTitle(text: "讲解", isShown: true))
        // Loaded: the card's own title, whatever was there before and wherever the timer is.
        for visible in [false, true] {
            XCTAssertEqual(QuietProgress.title("排除", held: "唯余", loading: false, visible: visible),
                           QuietTitle(text: "排除", isShown: true))
            XCTAssertEqual(QuietProgress.title("排除", held: nil, loading: false, visible: visible),
                           QuietTitle(text: "排除", isShown: true))
        }
    }

    // MARK: - Glass chrome

    /// 0.2 s while motion is on; with Reduce Motion the end state at once.
    func testClosedGateHasNoAnimation() {
        XCTAssertEqual(ChromeMotion.duration, 0.2, accuracy: 1e-12)
        XCTAssertNotNil(ChromeMotion.animation(true))
        XCTAssertNil(ChromeMotion.animation(false))
        XCTAssertNil(ChromeMotion.animation(BoardMotion.isOn(reduceMotion: true, config: UITestConfig())))
    }

    /// The idle hint's slots exist before a hint does. Whatever cells flash, the hint's place is one of them, so the
    /// capsule always has a slot to come into; and no layout keeps a slot it can never use.
    func testEveryIdleHintPlaceHasASlot() {
        let cases: [(size: CGSize, expected: [IdleHintPlacement])] = [
            (size: CGSize(width: 402, height: 724), expected: [IdleHintPlacement.gap]),
            (size: CGSize(width: 390, height: 709), expected: [IdleHintPlacement.gap]),
            (size: CGSize(width: 440, height: 805), expected: [IdleHintPlacement.gap]),
            (size: CGSize(width: 1376, height: 938), expected: [IdleHintPlacement.aboveControls]),
            (size: CGSize(width: 1032, height: 1282),
             expected: [IdleHintPlacement.insideBoard(top: false), IdleHintPlacement.insideBoard(top: true)]),
            (size: CGSize(width: 320, height: 558),
             expected: [IdleHintPlacement.insideBoard(top: false), IdleHintPlacement.insideBoard(top: true)]),
        ]
        for item in cases {
            let metrics: GameMetrics = GameMetrics(size: item.size)
            let height: CGFloat = IdleHintPlacement.bannerHeight(metrics: metrics, base: 32)
            let slots: [IdleHintPlacement] = IdleHintPlacement.possible(metrics: metrics, height: height)
            XCTAssertEqual(slots, item.expected, "\(item.size)")
            for cell in 0..<81 {
                let place: IdleHintPlacement = IdleHintPlacement.choose(metrics: metrics, height: height,
                                                                        flashed: [cell])
                XCTAssertTrue(slots.contains(place), "cell \(cell) in \(item.size): \(place)")
            }
        }
    }
}
