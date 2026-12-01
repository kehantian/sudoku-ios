import XCTest
import SudokuCore

final class SeedSourceTests: XCTestCase {

    private func decode(_ json: String) throws -> SeedSource {
        let data: Data = Data(json.utf8)
        return try JSONDecoder().decode(SeedSource.self, from: data)
    }

    func testInfiniteRoundTrip() throws {
        let source = SeedSource.infinite(12)
        let data: Data = try JSONEncoder().encode(source)
        let object = try JSONSerialization.jsonObject(with: data, options: [])
        let dict: [String: Any] = (object as? [String: Any]) ?? [:]
        XCTAssertEqual(dict["kind"] as? String, "infinite")
        XCTAssertEqual(dict["index"] as? Int, 12)
        XCTAssertEqual(dict.count, 2)
        let back: SeedSource = try JSONDecoder().decode(SeedSource.self, from: data)
        XCTAssertEqual(back, source)

        XCTAssertEqual(try decode("{\"kind\":\"infinite\",\"index\":3}"), SeedSource.infinite(3))

        let request = GenerationRequest(mode: .killer, difficulty: .customKiller(KillerCustom(maxCageSize: 3, givens: 2)),
                                        source: .infinite(7))
        let requestData: Data = try JSONEncoder().encode(request)
        let requestBack: GenerationRequest = try JSONDecoder().decode(GenerationRequest.self, from: requestData)
        XCTAssertEqual(requestBack, request)
    }

    func testLegacyLevelAndRandomJSONStillDecode() throws {
        XCTAssertEqual(try decode("{\"kind\":\"level\",\"level\":3}"), SeedSource.level(3))
        XCTAssertEqual(try decode("{\"kind\":\"random\",\"seed\":\"ffffffffffffffff\"}"), SeedSource.random(UInt64.max))
        XCTAssertEqual(try decode("{\"kind\":\"random\",\"seed\":\"3039\"}"), SeedSource.random(12_345))

        // Encoding of the existing cases is unchanged.
        let levelData: Data = try JSONEncoder().encode(SeedSource.level(3))
        let levelObject = try JSONSerialization.jsonObject(with: levelData, options: [])
        let levelDict: [String: Any] = (levelObject as? [String: Any]) ?? [:]
        XCTAssertEqual(levelDict["kind"] as? String, "level")
        XCTAssertEqual(levelDict["level"] as? Int, 3)
        XCTAssertEqual(levelDict.count, 2)

        let randomData: Data = try JSONEncoder().encode(SeedSource.random(UInt64.max))
        let randomObject = try JSONSerialization.jsonObject(with: randomData, options: [])
        let randomDict: [String: Any] = (randomObject as? [String: Any]) ?? [:]
        XCTAssertEqual(randomDict["kind"] as? String, "random")
        XCTAssertEqual(randomDict["seed"] as? String, "ffffffffffffffff")
        XCTAssertEqual(randomDict.count, 2)
    }

    func testUnknownKindThrows() {
        XCTAssertThrowsError(try decode("{\"kind\":\"endless\",\"index\":3}"))
        XCTAssertThrowsError(try decode("{\"kind\":\"infinite\"}"))
        XCTAssertThrowsError(try decode("{\"kind\":\"infinite\",\"level\":3}"))
        XCTAssertThrowsError(try decode("{\"index\":3}"))
        XCTAssertThrowsError(try decode("{\"kind\":\"random\",\"seed\":\"xyz\"}"))
    }
}
