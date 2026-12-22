import XCTest

/// Pure checks of the home probe parser and its checkers (`HomeProbeRecord`, Y3c plan §1.4). No app launch: they run
/// in the UI-test runner in well under a second. The traces are hand-built in the probe's format; the review traces
/// A, B and C (B5-2) are rejected by `monotoneProblem` in their old shape (the page grew back) and accepted in the
/// new one (the latch keeps the frame with the most chrome).
final class HomeProbeParserTests: XCTestCase {

    private static let head: String = "w=402.0 h=609.0 y=153.0 ta=106.0 wide=0 hero=172.2 tile=114.4 mini=140.2 hold=0 "
        + "lat=609.0@153.0 "

    private let valid: String = HomeProbeParserTests.head
        + "ev=N1:1765000000000:0.0@0.0>0.0,F1:1765000000012:609.0@153.0>609.0"

    /// A label with the standard head and `events` as its trace.
    private func label(_ events: [String]) -> String {
        return HomeProbeParserTests.head + "ev=" + events.joined(separator: ",")
    }

    private func record(_ events: [String], file: StaticString = #filePath, line: UInt = #line) -> HomeProbeRecord? {
        let parsed: HomeProbeRecord? = HomeProbeRecord.parse(label(events))
        XCTAssertNotNil(parsed, "trace does not parse: " + events.joined(separator: ","), file: file, line: line)
        return parsed
    }

    func testValidLabelParses() throws {
        let r = try XCTUnwrap(HomeProbeRecord.parse(valid))
        XCTAssertEqual(r.width, 402.0)
        XCTAssertEqual(r.height, 609.0)
        XCTAssertEqual(r.minY, 153.0)
        XCTAssertEqual(r.allowance, 106.0)
        XCTAssertFalse(r.wide)
        XCTAssertEqual(r.hero, 172.2)
        XCTAssertEqual(r.tile, 114.4)
        XCTAssertEqual(r.mini, 140.2)
        XCTAssertFalse(r.holding)
        XCTAssertEqual(r.latchedHeight, 609.0)
        XCTAssertEqual(r.latchedMinY, 153.0)
        XCTAssertEqual(r.events, [
            HomeProbeEvent(kind: "N", empty: true, time: 1765000000000, height: 0, minY: 0, viewportHeight: 0),
            HomeProbeEvent(kind: "F", empty: true, time: 1765000000012, height: 609, minY: 153, viewportHeight: 609),
        ])
        // An empty trace and negative edges are well-formed.
        let quiet = try XCTUnwrap(HomeProbeRecord.parse("w=1376.0 h=878.0 y=-2.0 ta=38.0 wide=1 hero=760.0 "
            + "tile=193.3 mini=483.5 hold=1 lat=878.0@-2.0 ev="))
        XCTAssertEqual(quiet.events, [])
        XCTAssertEqual(quiet.minY, -2.0)
        XCTAssertTrue(quiet.wide)
        XCTAssertTrue(quiet.holding)
    }

    func testMalformedLabelsAreRejected() {
        let malformed: [String] = [
            "",
            // A missing key.
            "w=402.0 h=609.0 y=153.0 ta=106.0 wide=0 hero=172.2 tile=114.4 mini=140.2 hold=0 ev=",
            // Wrong order.
            "h=609.0 w=402.0 y=153.0 ta=106.0 wide=0 hero=172.2 tile=114.4 mini=140.2 hold=0 lat=609.0@153.0 ev=",
            // 609 without a decimal.
            "w=402.0 h=609 y=153.0 ta=106.0 wide=0 hero=172.2 tile=114.4 mini=140.2 hold=0 lat=609.0@153.0 ev=",
            // Two decimals, a flag that is not 0 / 1, a latch without its edge.
            "w=402.0 h=609.00 y=153.0 ta=106.0 wide=0 hero=172.2 tile=114.4 mini=140.2 hold=0 lat=609.0@153.0 ev=",
            "w=402.0 h=609.0 y=153.0 ta=106.0 wide=2 hero=172.2 tile=114.4 mini=140.2 hold=0 lat=609.0@153.0 ev=",
            "w=402.0 h=609.0 y=153.0 ta=106.0 wide=0 hero=172.2 tile=114.4 mini=140.2 hold=0 lat=609.0 ev=",
            // Out-of-order events.
            label(["F1:1765000000012:609.0@153.0>609.0", "N1:1765000000000:0.0@0.0>0.0"]),
            // A trailing comma, an unknown kind, a bad path flag, a missing viewport height.
            valid + ",",
            label(["Q1:1765000000000:609.0@153.0>609.0"]),
            label(["F2:1765000000000:609.0@153.0>609.0"]),
            label(["F1:1765000000000:609.0@153.0"]),
            label(["F1:1765000000000:609.0@153.0>609"]),
        ]
        for text in malformed {
            XCTAssertNil(HomeProbeRecord.parse(text), "accepted: '" + text + "'")
        }
    }

    // MARK: - A1: no relayout from the push to the end

    func testLayoutProblem() {
        let good = record(["F1:100:609.0@153.0>609.0", "N0:200:609.0@153.0>609.0", "F0:210:660.0@153.0>609.0",
                           "N1:900:660.0@153.0>609.0", "F1:1000:609.0@153.0>609.0", "S1:1600:609.0@153.0>609.0"])
        XCTAssertNil(good?.layoutProblem(restHeight: 609, fromPush: 150, slack: 0.5))
        let moved = record(["N0:200:609.0@153.0>609.0", "F0:210:660.0@153.0>660.0", "N1:900:660.0@153.0>660.0"])
        XCTAssertNotNil(moved?.layoutProblem(restHeight: 609, fromPush: 150, slack: 0.5))
        // No push after `fromPush`, and the trace reaches back before it: nothing to check against.
        let noPush = record(["N0:100:609.0@153.0>609.0", "F0:110:660.0@153.0>609.0"])
        XCTAssertNotNil(noPush?.layoutProblem(restHeight: 609, fromPush: 150, slack: 0.5))
        // A truncated trace that starts after the push: every event is checked.
        let truncated = record(["F0:300:660.0@153.0>609.0", "N1:900:660.0@153.0>609.0"])
        XCTAssertNil(truncated?.layoutProblem(restHeight: 609, fromPush: 150, slack: 0.5))
    }

    // MARK: - A2: every frame change within the cap budget

    func testSettleProblem() {
        let quick = record(["N0:200:609.0@153.0>609.0", "F0:210:660.0@153.0>609.0", "N1:1000:660.0@153.0>609.0",
                            "F1:1410:609.0@153.0>609.0", "F1:1500:609.0@153.0>609.0"])
        XCTAssertEqual(quick?.settleDelay, 410)
        XCTAssertNil(quick?.settleProblem(budgetMs: 1500))
        let late = record(["N0:200:609.0@153.0>609.0", "F0:210:660.0@153.0>609.0", "N1:1000:660.0@153.0>609.0",
                           "F1:2600:609.0@153.0>609.0"])
        XCTAssertEqual(late?.settleDelay, 1600)
        XCTAssertNotNil(late?.settleProblem(budgetMs: 1500))
        let noCommit = record(["N0:200:609.0@153.0>609.0", "F0:210:660.0@153.0>609.0"])
        XCTAssertNotNil(noCommit?.settleProblem(budgetMs: 1500))
    }

    // MARK: - A3: no frame with more chrome than rest after the commit

    func testChromeProblem() {
        let fine = record(["N1:1000:660.0@153.0>609.0", "F1:1100:630.0@153.0>609.0", "F1:1200:609.0@153.0>609.0"])
        XCTAssertNil(fine?.chromeProblem(restHeight: 609, restMinY: 153, slack: 0.5))
        // iPad: 1010 @ 190 lies inside the rest frame 1050 @ 150 (B4-3's sub-rest transient).
        let inside = record(["N1:1000:1100.0@100.0>1050.0", "F1:1100:1010.0@190.0>1010.0",
                             "F1:1200:1050.0@150.0>1010.0"])
        XCTAssertNotNil(inside?.chromeProblem(restHeight: 1050, restMinY: 150, slack: 0.5))
    }

    // MARK: - B: the page never grows back after a pushed-launch pop (review traces A, B, C)

    func testMonotoneProblemOnTheReviewTraces() {
        // Trace A (iPad): 1075 @ 125 → 1050 @ 150 → 1075 @ 125. Old: the latch recovered 1075 (grew back).
        let oldA = record(["N0:0:0.0@0.0>0.0", "F0:10:1100.0@100.0>1100.0", "N1:1000:1100.0@100.0>1100.0",
                           "F1:1100:1075.0@125.0>1075.0", "F1:1200:1050.0@150.0>1050.0",
                           "F1:1300:1075.0@125.0>1075.0"])
        XCTAssertNotNil(oldA?.monotoneProblem(slack: 0.5))
        let newA = record(["N0:0:0.0@0.0>0.0", "F0:10:1100.0@100.0>1100.0", "N1:1000:1100.0@100.0>1100.0",
                           "F1:1100:1075.0@125.0>1075.0", "F1:1200:1050.0@150.0>1050.0",
                           "F1:1300:1075.0@125.0>1050.0", "F1:1400:1050.0@150.0>1050.0",
                           "S1:2000:1050.0@150.0>1050.0"])
        XCTAssertNil(newA?.monotoneProblem(slack: 0.5))
        // A cap that adopts a taller last frame is one relayout: caught as well (A3 guards the cause on CI).
        let capGrows = record(["N1:1000:1100.0@100.0>1100.0", "F1:1200:1010.0@190.0>1010.0",
                               "F1:1300:1050.0@150.0>1010.0", "X1:2500:1050.0@150.0>1050.0"])
        XCTAssertNotNil(capGrows?.monotoneProblem(slack: 0.5))
        // Trace B (iPad, no pushed report): 1100 @ 100 → 1050 @ 150 → 1100 @ 100.
        let oldB = record(["N0:0:0.0@0.0>0.0", "N1:1000:0.0@0.0>0.0", "F1:1100:1100.0@100.0>1100.0",
                           "F1:1200:1050.0@150.0>1050.0", "F1:1300:1100.0@100.0>1100.0"])
        XCTAssertNotNil(oldB?.monotoneProblem(slack: 0.5))
        let newB = record(["N0:0:0.0@0.0>0.0", "N1:1000:0.0@0.0>0.0", "F1:1100:1100.0@100.0>1100.0",
                           "F1:1200:1050.0@150.0>1050.0", "F1:1300:1100.0@100.0>1050.0",
                           "F1:1400:1050.0@150.0>1050.0", "S1:2000:1050.0@150.0>1050.0"])
        XCTAssertNil(newB?.monotoneProblem(slack: 0.5))
        // Trace C (iPhone, inline title): 764 @ 108 → 712 @ 160 → 764 @ 108.
        let oldC = record(["N0:0:0.0@0.0>0.0", "N1:1000:0.0@0.0>0.0", "F1:1100:764.0@108.0>764.0",
                           "F1:1200:712.0@160.0>712.0", "F1:1300:764.0@108.0>764.0"])
        XCTAssertNotNil(oldC?.monotoneProblem(slack: 0.5))
        let newC = record(["N0:0:0.0@0.0>0.0", "N1:1000:0.0@0.0>0.0", "F1:1100:764.0@108.0>764.0",
                           "F1:1200:712.0@160.0>712.0", "F1:1300:764.0@108.0>712.0",
                           "F1:1400:712.0@160.0>712.0", "S1:2000:712.0@160.0>712.0"])
        XCTAssertNil(newC?.monotoneProblem(slack: 0.5))
        let noCommit = record(["N0:0:0.0@0.0>0.0", "F0:10:763.0@160.0>763.0"])
        XCTAssertNotNil(noCommit?.monotoneProblem(slack: 0.5))
    }
}
