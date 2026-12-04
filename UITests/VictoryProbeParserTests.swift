import XCTest

/// Pure checks of the victory probe parser and its motion / board checks (`VictoryProbeRecord`, APP-8 review fixes).
/// No app launch: they run in the UI-test runner in well under a second.
final class VictoryProbeParserTests: XCTestCase {

    private let played: String = "stages=0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15 skip=-1 board=16.0,118.0,370.0,370.0"

    func testPlayedSequencePasses() throws {
        let record = try XCTUnwrap(VictoryProbeRecord.parse(played))
        XCTAssertEqual(record.stages.count, 16)
        XCTAssertEqual(record.skippedAtMs, -1)
        XCTAssertEqual(record.board, CGRect(x: 16, y: 118, width: 370, height: 370))
        XCTAssertNil(record.motionProblem)
        XCTAssertNil(record.boardProblem(before: CGRect(x: 16.2, y: 117.7, width: 370, height: 370), slack: 0.5))
        // Coalesced updates may drop stages; one intermediate stage before the final frame is enough.
        let sparse = try XCTUnwrap(VictoryProbeRecord.parse("stages=0,4,15 skip=-1 board=16.0,118.0,370.0,370.0"))
        XCTAssertNil(sparse.motionProblem)
    }

    /// The record fixture (test20) needs exactly 0…15 and no skip (review fixes): gaps, a skip or an early jump fail.
    func testRecordPlayNeedsEveryStage() throws {
        let record = try XCTUnwrap(VictoryProbeRecord.parse(played))
        XCTAssertNil(record.recordPlayProblem)
        XCTAssertEqual(record.stages, Array(0...15))
        let failing: [String] = [
            "stages=0,4,15 skip=-1 board=16.0,118.0,370.0,370.0",
            "stages=0,1,2,3,4,5,6,7,8,9,11,12,13,14,15 skip=-1 board=16.0,118.0,370.0,370.0",
            "stages=0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15 skip=420 board=16.0,118.0,370.0,370.0",
            "stages=0,1,2,15 skip=420 board=16.0,118.0,370.0,370.0",
        ]
        for label in failing {
            let parsed = try XCTUnwrap(VictoryProbeRecord.parse(label), label)
            XCTAssertNotNil(parsed.recordPlayProblem, "accepted: '" + label + "'")
        }
    }

    /// A sequence that jumped straight to the final frame, was skipped, or did not settle must fail.
    func testSkippedOrStillSequenceFails() throws {
        let failing: [String] = [
            "stages=15 skip=-1 board=16.0,118.0,370.0,370.0",
            "stages=0,15 skip=-1 board=16.0,118.0,370.0,370.0",
            "stages=0,1,2,15 skip=420 board=16.0,118.0,370.0,370.0",
            "stages=0,1,2,3 skip=-1 board=16.0,118.0,370.0,370.0",
            "stages=0,5,3,15 skip=-1 board=16.0,118.0,370.0,370.0",
            // CI run 47307200644 (probe recorded from onAppear / onChange): late initial stage, repeated stage.
            "stages=3,1,2,4,5,11,12,13,14,15 skip=-1 board=12.8,109.0,364.5,364.5",
            "stages=1,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15 skip=-1 board=12.0,124.0,378.0,378.0",
            // Not starting at the backdrop, or a stage shown twice (CI fixes: strictly ascending from 0).
            "stages=1,2,3,15 skip=-1 board=16.0,118.0,370.0,370.0",
            "stages=0,1,1,2,15 skip=-1 board=16.0,118.0,370.0,370.0",
        ]
        for label in failing {
            let record = try XCTUnwrap(VictoryProbeRecord.parse(label), label)
            XCTAssertNotNil(record.motionProblem, "accepted: '" + label + "'")
        }
    }

    func testBoardMoveFails() throws {
        let record = try XCTUnwrap(VictoryProbeRecord.parse(played))
        XCTAssertNotNil(record.boardProblem(before: CGRect(x: 16, y: 120, width: 370, height: 370), slack: 0.5))
        XCTAssertNotNil(record.boardProblem(before: CGRect(x: 16, y: 118, width: 360, height: 360), slack: 0.5))
        let empty = try XCTUnwrap(VictoryProbeRecord.parse("stages=0,4,15 skip=-1 board=0.0,0.0,0.0,0.0"))
        XCTAssertNotNil(empty.boardProblem(before: CGRect.zero, slack: 0.5))
    }

    func testMalformedLabelsAreRejected() {
        let malformed: [String] = [
            "",
            "stages= skip=-1 board=16.0,118.0,370.0,370.0",
            "stages=0,1,15 board=16.0,118.0,370.0,370.0",
            "stages=0,1,15 skip=-1 board=16.0,118.0,370.0",
            "stages=0,1,15 skip=-1 board=16,118,370,370",
            "stages=0,1,16 skip=-1 board=16.0,118.0,370.0,370.0",
            "stages=0,x,15 skip=-1 board=16.0,118.0,370.0,370.0",
            "skip=-1 stages=0,1,15 board=16.0,118.0,370.0,370.0",
            "stages=0,1,15 skip=-2 board=16.0,118.0,370.0,370.0",
        ]
        for label in malformed {
            XCTAssertNil(VictoryProbeRecord.parse(label), "accepted: '" + label + "'")
        }
    }
}
