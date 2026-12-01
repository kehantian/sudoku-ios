import XCTest
import SudokuCore

final class PRNGTests: XCTestCase {

    // MARK: - SplitMix64 streams

    private func stream(seed: UInt64, count: Int) -> [UInt64] {
        var rng = SplitMix64(seed: seed)
        var out: [UInt64] = []
        for _ in 0..<count { out.append(rng.next()) }
        return out
    }

    func testSplitMix64Seed0() {
        let expected: [UInt64] = [0xE220_A839_7B1D_CDAF, 0x6E78_9E6A_A1B9_65F4, 0x06C4_5D18_8009_454F, 0xF88B_B8A8_724C_81EC]
        XCTAssertEqual(stream(seed: 0, count: 4), expected)
    }

    func testSplitMix64Seed1() {
        let expected: [UInt64] = [0x910A_2DEC_8902_5CC1, 0xBEEB_8DA1_658E_EC67, 0xF893_A2EE_FB32_555E, 0x71C1_8690_EE42_C90B]
        XCTAssertEqual(stream(seed: 1, count: 4), expected)
    }

    func testSplitMix64SeedDeadBeef() {
        let expected: [UInt64] = [0x4ADF_B90F_68C9_EB9B, 0xDE58_6A31_41A1_0922, 0x021F_BC2F_8E1C_FC1D, 0x7466_CE73_7BE1_6790]
        XCTAssertEqual(stream(seed: 0xDEAD_BEEF, count: 4), expected)
    }

    func testSameSeedSameStream() {
        XCTAssertEqual(stream(seed: 123_456_789, count: 100), stream(seed: 123_456_789, count: 100))
        XCTAssertNotEqual(stream(seed: 123_456_789, count: 4), stream(seed: 123_456_790, count: 4))
    }

    func testStateAdvancesByGoldenGamma() {
        var rng = SplitMix64(seed: 5)
        _ = rng.next()
        XCTAssertEqual(rng.state, UInt64(5) &+ 0x9E37_79B9_7F4A_7C15)
    }

    // MARK: - below / shuffle

    func testBelowGoldenSeed42() {
        var rng = SplitMix64(seed: 42)
        var out: [Int] = []
        for _ in 0..<10 { out.append(rng.below(9)) }
        XCTAssertEqual(out, [6, 1, 2, 3, 0, 7, 1, 7, 3, 5])
    }

    func testBelowGoldenMixedBoundsSeed7() {
        var rng = SplitMix64(seed: 7)
        let bounds: [Int] = [1, 2, 10, 81, 1000, 1_000_000]
        var out: [Int] = []
        for n in bounds { out.append(rng.below(n)) }
        XCTAssertEqual(out, [0, 0, 9, 47, 452, 249_431])
    }

    func testBelowAlwaysInRange() {
        var rng = SplitMix64(seed: 0xC0FF_EE00)
        for i in 0..<10_000 {
            let n = (i % 97) + 1
            let v = rng.below(n)
            XCTAssertTrue(v >= 0 && v < n, "below(\(n)) returned \(v)")
        }
    }

    func testShuffleGoldenSeed42() {
        var rng = SplitMix64(seed: 42)
        var a: [Int] = [0, 1, 2, 3, 4, 5, 6, 7, 8]
        rng.shuffle(&a)
        XCTAssertEqual(a, [5, 8, 4, 3, 0, 2, 7, 1, 6])
    }

    func testShuffleIsPermutationAndDeterministic() {
        var r1 = SplitMix64(seed: 99)
        var r2 = SplitMix64(seed: 99)
        var a: [Int] = Array(0..<81)
        var b: [Int] = Array(0..<81)
        r1.shuffle(&a)
        r2.shuffle(&b)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.sorted(), Array(0..<81))
    }

    func testShuffleOfTinyArraysUsesNoRandomness() {
        var rng = SplitMix64(seed: 77)
        var empty: [Int] = []
        var single: [Int] = [4]
        rng.shuffle(&empty)
        rng.shuffle(&single)
        XCTAssertEqual(rng.state, 77)
        XCTAssertEqual(empty, [])
        XCTAssertEqual(single, [4])
    }

    // MARK: - Hashing

    func testFnv1a64Goldens() {
        XCTAssertEqual(Hashing.fnv1a64(""), 0xCBF2_9CE4_8422_2325)
        XCTAssertEqual(Hashing.fnv1a64("a"), 0xAF63_DC4C_8601_EC8C)
        XCTAssertEqual(Hashing.fnv1a64("sudoku"), 0x6A21_6159_15B2_0678)
        XCTAssertEqual(Hashing.fnv1a64("sudoku-v1|classic|easy|1|0"), 0x01A0_8333_31C1_D8D7)
        XCTAssertEqual(Hashing.fnv1a64("sudoku-v1|killer|expert|30|0"), 0x72A8_7060_25B2_6EEA)
        XCTAssertEqual(Hashing.fnv1a64("sudoku-v1|classic|hard|12|1"), 0xA38E_F2F9_A241_6069)
    }

    func testFnv1a64BytesMatchesString() {
        let bytes: [UInt8] = Array("sudoku".utf8)
        XCTAssertEqual(Hashing.fnv1a64(bytes), Hashing.fnv1a64("sudoku"))
        let raw: [UInt8] = [1, 2, 3]
        XCTAssertEqual(Hashing.fnv1a64(raw), 0xD0AA_6218_672C_F5AB)
    }

    func testMix64Goldens() {
        XCTAssertEqual(Hashing.mix64(0), 0xE220_A839_7B1D_CDAF)
        XCTAssertEqual(Hashing.mix64(0xCBF2_9CE4_8422_2325), 0xC381_7C01_6BA4_FF30)
        XCTAssertEqual(Hashing.mix64(0xAF63_DC4C_8601_EC8C), 0x5F29_C2AA_DD9B_8527)
        XCTAssertEqual(Hashing.mix64(0x6A21_6159_15B2_0678), 0xEDF1_B3CA_E033_F19E)
    }

    // MARK: - Seed derivation

    func testBaseSeedGoldens() {
        XCTAssertEqual(SeedDerivation.baseSeed(forKey: ""), 0xC381_7C01_6BA4_FF30)
        XCTAssertEqual(SeedDerivation.baseSeed(forKey: "a"), 0x5F29_C2AA_DD9B_8527)
        XCTAssertEqual(SeedDerivation.baseSeed(forKey: "sudoku"), 0xEDF1_B3CA_E033_F19E)
        XCTAssertEqual(SeedDerivation.baseSeed(forKey: "sudoku-v1|classic|easy|1|0"), 0x82B8_8646_D893_744D)
        XCTAssertEqual(SeedDerivation.baseSeed(forKey: "sudoku-v1|killer|expert|30|0"), 0x324C_FA07_E85E_25AC)
        XCTAssertEqual(SeedDerivation.baseSeed(forKey: "sudoku-v1|classic|hard|12|1"), 0x4CC8_46CB_0AC6_EB02)
    }

    func testLevelKey() {
        XCTAssertEqual(SeedDerivation.version, "sudoku-v1")
        XCTAssertEqual(SeedDerivation.levelKey(mode: "classic", difficultyKey: "easy", level: 1, sub: 0),
                       "sudoku-v1|classic|easy|1|0")
        XCTAssertEqual(SeedDerivation.levelKey(mode: "killer", difficultyKey: "expert", level: 30, sub: 0),
                       "sudoku-v1|killer|expert|30|0")
        XCTAssertEqual(SeedDerivation.levelKey(mode: "classic", difficultyKey: "hard", level: 12, sub: 1),
                       "sudoku-v1|classic|hard|12|1")
    }

    func testRandomKey() {
        let key = SeedDerivation.randomKey(mode: "classic", difficultyKey: "easy", randomSeed: 12_345)
        XCTAssertEqual(key, "sudoku-v1|classic|easy|r12345|0")
        XCTAssertEqual(SeedDerivation.baseSeed(forKey: key), 0x9D3A_4328_E840_E9C0)
        let maxKey = SeedDerivation.randomKey(mode: "killer", difficultyKey: "custom-m4-g0", randomSeed: UInt64.max)
        XCTAssertEqual(maxKey, "sudoku-v1|killer|custom-m4-g0|r18446744073709551615|0")
        XCTAssertEqual(SeedDerivation.baseSeed(forKey: maxKey), 0x84F1_2061_4F77_A416)
    }

    func testInfiniteKey() {
        let key = SeedDerivation.infiniteKey(mode: "classic", difficultyKey: "easy", index: 12, sub: 0)
        XCTAssertEqual(key, "sudoku-v1|inf|classic|easy|12|0")
        XCTAssertEqual(SeedDerivation.baseSeed(forKey: key), 0x484D_7B59_A5A3_1E00)
        let customKey = SeedDerivation.infiniteKey(mode: "killer", difficultyKey: "custom-m4-g0", index: 3, sub: 1)
        XCTAssertEqual(customKey, "sudoku-v1|inf|killer|custom-m4-g0|3|1")
        XCTAssertEqual(SeedDerivation.baseSeed(forKey: customKey), 0xC7C4_21BE_04DC_71BA)

        let levelKey = SeedDerivation.levelKey(mode: "classic", difficultyKey: "easy", level: 12, sub: 0)
        XCTAssertNotEqual(key, levelKey)
        XCTAssertNotEqual(SeedDerivation.baseSeed(forKey: key), SeedDerivation.baseSeed(forKey: levelKey))

        let fields: [String] = key.components(separatedBy: "|")
        XCTAssertEqual(fields.count, 6)
        XCTAssertEqual(fields[0], SeedDerivation.version)
        XCTAssertEqual(fields[1], "inf")
        XCTAssertEqual(levelKey.components(separatedBy: "|").count, 5)
    }

    func testAttemptSeeds() {
        let base: UInt64 = 0x82B8_8646_D893_744D
        let expected: [UInt64] = [0x8E37_F6BF_1424_7660, 0x80D6_890B_24D6_F0AF, 0x8979_646C_2697_0601]
        var got: [UInt64] = []
        for a in 0..<3 { got.append(SeedDerivation.attemptSeed(base: base, attempt: a)) }
        XCTAssertEqual(got, expected)
    }

    // MARK: - Board tables (support code shared with later batches)

    func testBoardTables() {
        XCTAssertEqual(Board.cellCount, 81)
        XCTAssertEqual(Board.allDigits, 0x1FF)
        XCTAssertEqual(Board.units.count, 27)
        for unit in Board.units {
            XCTAssertEqual(unit.count, 9)
            XCTAssertEqual(unit, unit.sorted())
        }
        XCTAssertEqual(Board.units[0], [0, 1, 2, 3, 4, 5, 6, 7, 8])
        XCTAssertEqual(Board.units[9], [0, 9, 18, 27, 36, 45, 54, 63, 72])
        XCTAssertEqual(Board.units[26], [60, 61, 62, 69, 70, 71, 78, 79, 80])
        for i in 0..<81 {
            XCTAssertEqual(Board.peers[i].count, 20)
            XCTAssertFalse(Board.peers[i].contains(i))
            XCTAssertEqual(Board.rowOf[i] * 9 + Board.colOf[i], i)
            XCTAssertEqual(Board.index(row: Board.rowOf[i], col: Board.colOf[i]), i)
            XCTAssertTrue(Board.units[18 + Board.boxOf[i]].contains(i))
        }
        XCTAssertEqual(Board.boxOf[40], 4)
        XCTAssertEqual(Board.boxOf[80], 8)
        XCTAssertEqual(Board.neighbors4[0], [1, 9])
        XCTAssertEqual(Board.neighbors4[40], [31, 39, 41, 49])
        XCTAssertEqual(Board.neighbors4[80], [71, 79])
        XCTAssertEqual(Board.bit(0), 0)
        XCTAssertEqual(Board.bit(1), 1)
        XCTAssertEqual(Board.bit(9), 0x100)
    }
}
