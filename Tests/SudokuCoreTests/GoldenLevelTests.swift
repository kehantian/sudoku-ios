import Foundation
import XCTest
import SudokuCore

/// Text formats shared by the `[golden]` print lines, the baked comparison and the roll-up encoding.
///
/// Sample payload (one line per sample, after the label):
///   "fp=0x<16 hex> level=<grade.level> solved=<true|false> counts=<techniqueCounts joined by ','> inBand=<true|false>"
/// `fp` is `Fingerprint.puzzle`; hex is lowercase, zero-padded to 16 digits, without separators.
///
/// Roll-up encoding of one (mode, preset) list: for every level n in 1...300, in order, the record
///   "<n> <sample payload>\n"   (or "<n> missing\n" when `PuzzleGenerator.generate` returned nil),
/// all records concatenated without separators; the hash is `Hashing.fnv1a64` over the UTF-8 bytes of that
/// string (ASCII only). The roll-up payload is "hash=0x<16 hex>".
enum GoldenFormat {

    /// "0x" + 16 lowercase hex digits.
    static func hex(_ value: UInt64) -> String {
        let digits: String = String(value, radix: 16, uppercase: false)
        let padding: String = String(repeating: "0", count: max(0, 16 - digits.count))
        return "0x" + padding + digits
    }

    static func payload(fingerprint: UInt64, grade: Grade, inBand: Bool) -> String {
        let counts: [String] = grade.techniqueCounts.map { (c: Int) -> String in String(c) }
        var s: String = "fp=" + hex(fingerprint)
        s += " level=" + String(grade.level)
        s += " solved=" + (grade.solved ? "true" : "false")
        s += " counts=" + counts.joined(separator: ",")
        s += " inBand=" + (inBand ? "true" : "false")
        return s
    }

    static func payload(_ entry: LevelCorpus.Entry) -> String {
        return payload(fingerprint: entry.fingerprint, grade: entry.grade, inBand: entry.inBand)
    }

    /// The roll-up string of levels 1...`levels` of `list` (see the type comment).
    static func rollupEncoding(_ list: LevelCorpus.List, levels: Int) -> String {
        var s: String = ""
        if levels < 1 { return s }
        for level in 1...levels {
            s += String(level) + " "
            if let entry = list.entry(level: level) {
                s += payload(entry)
            } else {
                s += "missing"
            }
            s += "\n"
        }
        return s
    }

    /// Parses baked lines "<label> <payload>" (split at the first space) into a table.
    /// Lines without a space and repeated labels are reported in `problems`.
    static func table(_ lines: [String]) -> (table: [String: String], problems: [String]) {
        var table: [String: String] = [:]
        var problems: [String] = []
        for line in lines {
            guard let space = line.firstIndex(of: " ") else {
                problems.append("baked line without payload: \(line)")
                continue
            }
            let label: String = String(line[line.startIndex..<space])
            let payload: String = String(line[line.index(after: space)...])
            if table[label] != nil {
                problems.append("baked label repeated: \(label)")
            }
            table[label] = payload
        }
        return (table, problems)
    }
}

/// Pins shipped level content before any later Core edit (teach E0a, PLAN-teach §6.1, D2).
///
/// Capture (GoldenLevelData.baked == false): both tests print every value as `[golden] ...` lines, then
/// fail once. Bake: copy the Core log's lines into `GoldenLevelData` (see that file) and set `baked`.
/// Baked: the same tests compare every computed payload with the baked one.
///
/// Print format (stable; parsed by the bake):
///   [golden] sample <mode>/<difficulty.key>/<n | inf-n> <sample payload>   (or "... missing")
///   [golden] sample-count <number of sample lines>
///   [golden] rollup <mode>/<preset> hash=0x<16 hex>
///   [golden] rollup-count <number of rollup lines>
final class GoldenLevelTests: XCTestCase {

    /// One computed value: a label and its payload, nil when `PuzzleGenerator.generate` returned nil.
    private struct Observation {
        let label: String
        let payload: String?
    }

    #if os(iOS)
    /// The simulator corpus holds levels 1...5 only (8-minute unit-test step).
    private static let sampleLevels: [Int] = [1, 2]
    #else
    private static let sampleLevels: [Int] = [1, 2, 150, 300]
    #endif
    private static let infiniteIndices: [Int] = [1, 2]
    /// 最高技巧 values whose `maxLevel` branches no preset digs with.
    private static let classicCustomTechniques: [Int] = [1, 4, 6, 7]
    private static let killerCustomCages: [Int] = [2, 5]

    // MARK: - Tests

    /// Levels 1, 2, 150, 300 of every mode and preset (iOS: 1 and 2), infinite indices 1 and 2 of every
    /// mode and preset, classic custom c32 with 最高技巧 1/4/6/7 and killer custom max cage 2/5 (level 1).
    func testLevelGoldensSample() {
        var observations: [Observation] = levelSamples()
        observations.append(contentsOf: generatedSamples())

        var failures: [String] = []
        for label in LevelCorpus.missing {
            failures.append("PuzzleGenerator.generate returned nil for corpus level \(label)")
        }
        for o in observations {
            if let payload = o.payload {
                print("[golden] sample \(o.label) \(payload)")
            } else {
                print("[golden] sample \(o.label) missing")
                failures.append("PuzzleGenerator.generate returned nil for sample \(o.label)")
            }
        }
        print("[golden] sample-count \(observations.count)")
        if GoldenLevelData.baked {
            failures.append(contentsOf: compare(observations, bakedLines: GoldenLevelData.sampleLines,
                                                kind: "sample", requireAllBaked: requireAllBakedSamples))
        }
        finish(failures: failures, kind: "sample", count: observations.count)
    }

    /// Core job only: one FNV-1a-64 hash per (mode, preset) over levels 1...300 (see `GoldenFormat`).
    func testLevelRollupHashes() {
        #if os(iOS)
        // Core job only: the simulator corpus holds levels 1...5, and the 8-minute step has no room for 2400.
        #else
        var failures: [String] = []
        var observations: [Observation] = []
        for list in LevelCorpus.lists {
            for level in list.missingLevels {
                failures.append("PuzzleGenerator.generate returned nil for \(list.label)/\(level)")
            }
            let covered: Int = list.entries.count + list.missingLevels.count
            if covered != LevelCatalog.levelCount {
                failures.append("\(list.label): corpus covers \(covered) levels, expected \(LevelCatalog.levelCount)")
            }
            let encoding: String = GoldenFormat.rollupEncoding(list, levels: LevelCatalog.levelCount)
            let payload: String = "hash=" + GoldenFormat.hex(Hashing.fnv1a64(encoding))
            print("[golden] rollup \(list.label) \(payload)")
            observations.append(Observation(label: list.label, payload: payload))
        }
        print("[golden] rollup-count \(observations.count)")
        if GoldenLevelData.baked {
            failures.append(contentsOf: compare(observations, bakedLines: GoldenLevelData.rollupLines,
                                                kind: "rollup", requireAllBaked: true))
        }
        finish(failures: failures, kind: "rollup", count: observations.count)
        #endif
    }

    // MARK: - Samples

    /// Core: every baked sample must be computed. iOS computes a subset (no levels 150 and 300).
    private var requireAllBakedSamples: Bool {
        #if os(iOS)
        return false
        #else
        return true
        #endif
    }

    /// Corpus levels in the order mode, preset, level.
    private func levelSamples() -> [Observation] {
        var result: [Observation] = []
        for mode in LevelCorpus.modes {
            for preset in LevelCorpus.presets {
                for level in GoldenLevelTests.sampleLevels {
                    let label: String = mode.rawValue + "/" + preset.rawValue + "/" + String(level)
                    let entry: LevelCorpus.Entry? = LevelCorpus.entry(mode: mode, preset: preset, level: level)
                    let payload: String? = entry.map { (e: LevelCorpus.Entry) -> String in GoldenFormat.payload(e) }
                    result.append(Observation(label: label, payload: payload))
                }
            }
        }
        return result
    }

    /// Infinite (mode, preset, index), then classic custom, then killer custom; generated here, not in the corpus.
    private func generatedSamples() -> [Observation] {
        var requests: [GenerationRequest] = []
        for mode in LevelCorpus.modes {
            for preset in LevelCorpus.presets {
                for index in GoldenLevelTests.infiniteIndices {
                    requests.append(GenerationRequest(mode: mode, difficulty: .preset(preset), source: .infinite(index)))
                }
            }
        }
        for technique in GoldenLevelTests.classicCustomTechniques {
            let custom = ClassicCustom(clues: ClassicCustom.defaultClues, maxTechnique: technique)
            requests.append(GenerationRequest(mode: .classic, difficulty: .customClassic(custom), source: .level(1)))
        }
        for cage in GoldenLevelTests.killerCustomCages {
            let custom = KillerCustom(maxCageSize: cage, givens: KillerCustom.defaultGivens)
            requests.append(GenerationRequest(mode: .killer, difficulty: .customKiller(custom), source: .level(1)))
        }
        return requests.map { (request: GenerationRequest) -> Observation in observe(request) }
    }

    private func observe(_ request: GenerationRequest) -> Observation {
        let label: String = sampleLabel(request)
        guard let gp = PuzzleGenerator.generate(request) else {
            return Observation(label: label, payload: nil)
        }
        let payload: String = GoldenFormat.payload(fingerprint: Fingerprint.puzzle(gp.puzzle), grade: gp.grade,
                                                   inBand: gp.inBand)
        return Observation(label: label, payload: payload)
    }

    /// "<mode>/<difficulty.key>/<n>" for levels, ".../inf-<n>" for infinite indices.
    private func sampleLabel(_ request: GenerationRequest) -> String {
        let source: String
        switch request.source {
        case .level(let n):
            source = String(n)
        case .infinite(let n):
            source = "inf-" + String(n)
        case .random(let seed):
            source = "random-" + GoldenFormat.hex(seed)
        }
        return request.mode.rawValue + "/" + request.difficulty.key + "/" + source
    }

    // MARK: - Comparison and failure

    /// Baked comparison: every computed payload must equal its baked line; with `requireAllBaked`, every
    /// baked label must also have been computed.
    private func compare(_ observations: [Observation], bakedLines: [String], kind: String,
                         requireAllBaked: Bool) -> [String] {
        let parsed: (table: [String: String], problems: [String]) = GoldenFormat.table(bakedLines)
        var failures: [String] = parsed.problems
        var computed: Set<String> = []
        for o in observations {
            computed.insert(o.label)
            guard let payload = o.payload else { continue }
            guard let expected = parsed.table[o.label] else {
                failures.append("no baked \(kind) for \(o.label)")
                continue
            }
            if payload != expected {
                failures.append("\(kind) \(o.label) changed: computed \"\(payload)\", baked \"\(expected)\"")
            }
        }
        if requireAllBaked {
            let unused: [String] = parsed.table.keys.filter { (label: String) -> Bool in !computed.contains(label) }
            for label in unused.sorted() {
                failures.append("baked \(kind) \(label) was not computed")
            }
        }
        return failures
    }

    /// Flushes the printed lines, then reports every failure; unbaked data fails once more at the very end.
    private func finish(failures: [String], kind: String, count: Int) {
        fflush(stdout)
        for message in failures {
            XCTFail(message)
        }
        if !GoldenLevelData.baked {
            XCTFail("Goldens not baked yet (GoldenLevelData.baked == false): copy the \(count) \"[golden] \(kind) \" lines "
                    + "of the Core log (logs-core/swift-test.log) into GoldenLevelData and set baked = true.")
        }
    }
}
