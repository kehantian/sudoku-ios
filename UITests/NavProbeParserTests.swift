import XCTest

/// Pure checks of the nav probe parser and pop validator (`NavProbeRecord`, fix-review M1). No app launch: they run in
/// the UI-test runner in well under a second.
final class NavProbeParserTests: XCTestCase {

    private let valid: String = "n=1 h=712.0 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 "
        + "ev=1764761230100:763.0,1764761234571:712.0"

    func testValidLabelParses() throws {
        let record = try XCTUnwrap(NavProbeRecord.parse(valid))
        XCTAssertEqual(record.pops, 1)
        XCTAssertEqual(record.height, 712.0)
        XCTAssertEqual(record.emptyAt, 1764761234567)
        XCTAssertEqual(record.pushAt, 1764761230001)
        XCTAssertEqual(record.popHeight, 763.0)
        XCTAssertEqual(record.appears, 3)
        XCTAssertEqual(record.disappears, 2)
        XCTAssertEqual(record.moves, 0)
        XCTAssertEqual(record.events, [NavProbeEvent(time: 1764761230100, height: 763.0),
                                       NavProbeEvent(time: 1764761234571, height: 712.0)])
        // An empty event list is well-formed (the validator decides whether it is enough).
        let quiet = try XCTUnwrap(NavProbeRecord.parse("n=0 h=712.0 empty=0 push=0 ph=0.0 ap=1 dis=0 mv=0 ev="))
        XCTAssertEqual(quiet.events, [])
    }

    /// Fix-review M1: before the fix a label such as `n=1 h=712.0 empty=<ms> ev=` (or a garbled one) passed the test's
    /// predicate and skipped the timing checks. Every malformed label must be rejected.
    func testMalformedLabelsAreRejected() {
        let malformed: [String] = [
            "",
            "n=1 h=712.0 empty=1764761234567 ev=",
            "n=1 h=712.0 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 ev=1764761234571:712.0",
            "h=712.0 n=1 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 ev=1764761234571:712.0",
            "n=1 h=712 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 ev=1764761234571:712.0",
            "n=1 h=712.0 empty=x push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 ev=1764761234571:712.0",
            "n=-1 h=712.0 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 ev=",
            "n=1 h=712.0 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 ev=1764761234571",
            "n=1 h=712.0 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 ev=1764761234571:712.0,",
            "n=1 h=712.0 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 ev=5:712.0,4:763.0",
            "n=1 h=712.0 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 ev=1:712.0 extra=1",
            "n=1  h=712.0 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 ev=",
        ]
        for label in malformed {
            XCTAssertNil(NavProbeRecord.parse(label), "accepted: '" + label + "'")
        }
    }

    /// Fix-review M1: the validator needs the pop itself (after the tap, after the last push), the bar height in the
    /// probe's own record, a settle within the budget and no grow-then-shrink.
    func testPopValidator() throws {
        let bar: Double = 712.0
        let tap: Int = 1764761234500
        let budget: Int = UITestSupport.popSettleBudgetMilliseconds
        let slack: Double = UITestSupport.probeHeightSlack
        let good = try XCTUnwrap(NavProbeRecord.parse(valid))
        XCTAssertNil(good.popProblem(barHeight: bar, tappedAt: tap, budget: budget, slack: slack))

        // The bar was already there when the path emptied, no change event after the push (iPad lesson list).
        let still = try XCTUnwrap(NavProbeRecord.parse(
            "n=1 h=712.0 empty=1764761234567 push=1764761230001 ph=712.0 ap=3 dis=2 mv=0 ev="))
        XCTAssertNil(still.popProblem(barHeight: bar, tappedAt: tap, budget: budget, slack: slack))

        let cases: [(String, String)] = [
            ("no pop", "n=0 h=712.0 empty=0 push=1764761230001 ph=0.0 ap=1 dis=0 mv=0 ev="),
            ("pop before the tap", "n=1 h=712.0 empty=1764761234000 push=1764761230001 ph=712.0 ap=3 dis=2 mv=0 ev="),
            ("push after the pop", "n=1 h=712.0 empty=1764761234567 push=1764761234600 ph=712.0 ap=3 dis=2 mv=0 ev="),
            ("h is not the bar height",
             "n=1 h=763.0 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 ev="),
            ("bar not seen by the probe at the pop",
             "n=1 h=712.0 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 ev="),
            ("late settle", "n=1 h=712.0 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 "
                + "ev=1764761235567:712.0"),
            ("grow then shrink", "n=1 h=712.0 empty=1764761234567 push=1764761230001 ph=712.0 ap=3 dis=2 mv=0 "
                + "ev=1764761234560:712.0,1764761234570:763.0,1764761234580:712.0"),
        ]
        for (name, label) in cases {
            let record = try XCTUnwrap(NavProbeRecord.parse(label), name)
            XCTAssertNotNil(record.popProblem(barHeight: bar, tappedAt: tap, budget: budget, slack: slack),
                            name + " must be rejected")
        }

        // 「教学」 root (draws under the bar): the no-bar sample at the pop start (before the path empties) is the
        // transition inset, not a relayout; the CI 47116911620 iPhone 17 record.
        let startSample = try XCTUnwrap(NavProbeRecord.parse(
            "n=1 h=712.0 empty=1764761234613 push=1764761230001 ph=763.0 ap=2 dis=1 mv=2 "
                + "ev=1764761234578:763.0,1764761234645:712.0"))
        XCTAssertNotNil(startSample.popProblem(barHeight: bar, tappedAt: 1764761234578, budget: budget, slack: slack))
        XCTAssertNil(startSample.popProblem(barHeight: bar, tappedAt: 1764761234578, budget: budget, slack: slack,
                                            rootDrawsUnderBar: true))
        // ...but a grow after the commit is still a failure for that root, and so is a late settle.
        let growAfterCommit = try XCTUnwrap(NavProbeRecord.parse(
            "n=1 h=712.0 empty=1764761234613 push=1764761230001 ph=712.0 ap=2 dis=1 mv=2 "
                + "ev=1764761234620:763.0,1764761234645:712.0"))
        XCTAssertNotNil(growAfterCommit.popProblem(barHeight: bar, tappedAt: 1764761234578, budget: budget,
                                                   slack: slack, rootDrawsUnderBar: true))
        let lateSettle = try XCTUnwrap(NavProbeRecord.parse(
            "n=1 h=712.0 empty=1764761234613 push=1764761230001 ph=763.0 ap=2 dis=1 mv=2 "
                + "ev=1764761234578:763.0,1764761235645:712.0"))
        XCTAssertNotNil(lateSettle.popProblem(barHeight: bar, tappedAt: 1764761234578, budget: budget, slack: slack,
                                              rootDrawsUnderBar: true))
    }
}
