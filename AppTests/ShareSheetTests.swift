import XCTest
import SudokuCore
@testable import Sudoku

/// Improvement plan C, slice S2: the 「存储图像」 state machine with a fake saver (Photos is never touched here), the
/// saver chosen per process, the shared file's name and the button texts.
final class ShareSheetTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    /// What a fake run saw.
    private final class Recorder {
        var calls: [(Data, String)] = []
        var pauses: [Double] = []
        /// The model's state while each pause ran (the result that is on the button).
        var shown: [ShareSaveState] = []
        /// The model's state while the saver ran.
        var during: [ShareSaveState] = []
        weak var model: ShareSaveModel?
    }

    @MainActor
    private func makeModel(_ result: PhotoSaveResult, _ recorder: Recorder) -> ShareSaveModel {
        let saver: PhotoSaver = PhotoSaver(kind: PhotoSaver.Kind.stub, save: { (data: Data, name: String) in
            await MainActor.run {
                recorder.calls.append((data, name))
                if let model = recorder.model {
                    recorder.during.append(model.state)
                }
            }
            return result
        })
        let model: ShareSaveModel = ShareSaveModel(saver: saver, pause: { (seconds: Double) in
            recorder.pauses.append(seconds)
            if let model = recorder.model {
                recorder.shown.append(model.state)
            }
        })
        recorder.model = model
        return model
    }

    @MainActor
    func testAuthorizedSaveShowsSavedThenIdle() async {
        let recorder: Recorder = Recorder()
        let model: ShareSaveModel = makeModel(PhotoSaveResult.saved, recorder)
        XCTAssertEqual(model.state, ShareSaveState.idle)
        let png: Data = Data([0x89, 0x50, 0x4E, 0x47])
        await model.save(png: png, fileName: "a.png")
        XCTAssertEqual(recorder.calls.count, 1)
        XCTAssertEqual(recorder.calls.first?.0, png)
        XCTAssertEqual(recorder.calls.first?.1, "a.png")
        XCTAssertEqual(recorder.during, [ShareSaveState.saving])
        XCTAssertEqual(recorder.shown, [ShareSaveState.saved])
        XCTAssertEqual(recorder.pauses, [ShareSaveModel.savedSeconds])
        XCTAssertEqual(model.state, ShareSaveState.idle, "the button goes back to 「存储图像」")
    }

    @MainActor
    func testDeniedShowsMessageThenIdle() async {
        let recorder: Recorder = Recorder()
        let model: ShareSaveModel = makeModel(PhotoSaveResult.denied, recorder)
        await model.save(png: Data([1]), fileName: "a.png")
        XCTAssertEqual(recorder.shown, [ShareSaveState.denied])
        XCTAssertEqual(recorder.pauses, [ShareSaveModel.messageSeconds])
        XCTAssertEqual(model.state, ShareSaveState.idle)
    }

    @MainActor
    func testErrorShowsMessageThenIdle() async {
        let recorder: Recorder = Recorder()
        let model: ShareSaveModel = makeModel(PhotoSaveResult.failed, recorder)
        await model.save(png: Data([1]), fileName: "a.png")
        XCTAssertEqual(recorder.shown, [ShareSaveState.failed])
        XCTAssertEqual(recorder.pauses, [ShareSaveModel.messageSeconds])
        XCTAssertEqual(model.state, ShareSaveState.idle)
    }

    /// A tap while a save is running or its result shows does nothing; after that the button works again.
    @MainActor
    func testSecondTapIsIgnoredUntilIdle() async {
        let recorder: Recorder = Recorder()
        let saver: PhotoSaver = PhotoSaver(kind: PhotoSaver.Kind.stub, save: { (_: Data, _: String) in
            await MainActor.run {
                recorder.calls.append((Data(), ""))
            }
            return PhotoSaveResult.saved
        })
        let model: ShareSaveModel = ShareSaveModel(saver: saver, pause: { (seconds: Double) in
            recorder.pauses.append(seconds)
            // A tap while 「已存储」 shows.
            if let shown = recorder.model {
                await shown.save(png: Data([2]), fileName: "b.png")
            }
        })
        recorder.model = model
        await model.save(png: Data([1]), fileName: "a.png")
        XCTAssertEqual(recorder.calls.count, 1, "the tap during 「已存储」 must not save again")
        XCTAssertEqual(model.state, ShareSaveState.idle)
        await model.save(png: Data([1]), fileName: "a.png")
        XCTAssertEqual(recorder.calls.count, 2, "idle again: the next tap saves")
        XCTAssertEqual(recorder.pauses.count, 2)
    }

    @MainActor
    func testResultMapping() {
        XCTAssertEqual(ShareSaveModel.shown(PhotoSaveResult.saved), ShareSaveState.saved)
        XCTAssertEqual(ShareSaveModel.shown(PhotoSaveResult.denied), ShareSaveState.denied)
        XCTAssertEqual(ShareSaveModel.shown(PhotoSaveResult.failed), ShareSaveState.failed)
        XCTAssertEqual(ShareSaveModel.seconds(ShareSaveState.saved), 1.5)
        XCTAssertEqual(ShareSaveModel.seconds(ShareSaveState.denied), 2.5)
        XCTAssertEqual(ShareSaveModel.seconds(ShareSaveState.failed), 2.5)
        XCTAssertEqual(ShareSaveModel.seconds(ShareSaveState.idle), 0)
        XCTAssertEqual(ShareSaveModel.seconds(ShareSaveState.saving), 0)
    }

    /// Photos is reached only by a real run: never in UI tests, never under XCTest.
    @MainActor
    func testSaverPerProcess() async {
        XCTAssertEqual(PhotoSaver.make(isUITest: true, isXCTest: false).kind, PhotoSaver.Kind.stub)
        XCTAssertEqual(PhotoSaver.make(isUITest: false, isXCTest: true).kind, PhotoSaver.Kind.stub)
        XCTAssertEqual(PhotoSaver.make(isUITest: false, isXCTest: false).kind, PhotoSaver.Kind.photos)
        XCTAssertTrue(PhotoSaver.isXCTest, "hosted tests must be recognised")
        XCTAssertEqual(PhotoSaver.make(isUITest: false).kind, PhotoSaver.Kind.stub, "this very process")
        let result: PhotoSaveResult = await PhotoSaver.stub.save(Data([1]), "a.png")
        XCTAssertEqual(result, PhotoSaveResult.saved)
    }

    @MainActor
    func testFileName() {
        XCTAssertEqual(ShareFile.name(parts: ["数独", "简单 · 3"]), "数独-简单-3.png")
        XCTAssertEqual(ShareFile.name(parts: ["Sudoku", "Easy · 12"]), "Sudoku-Easy-12.png")
        XCTAssertEqual(ShareFile.name(parts: ["a/b:c", " ../x "]), "a-b-c-x.png", "no path or reserved characters")
        XCTAssertEqual(ShareFile.name(parts: ["", " · "]), "sudoku.png")
        XCTAssertEqual(ShareFile.name(parts: []), "sudoku.png")

        let level: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                         difficulty: Difficulty.preset(Preset.easy),
                                                         source: SeedSource.level(3))
        let names: [(String, String)] = [("zh-Hans", "数独-简单-3.png"), ("zh-Hant", "數獨-簡單-3.png"),
                                         ("en", "Sudoku-Easy-3.png")]
        for (language, expected) in names {
            L10n.use(language: language)
            XCTAssertEqual(ShareFile.name(level), expected, language)
        }
    }

    /// The button texts in the three languages (catalog values).
    @MainActor
    func testButtonTexts() {
        let rows: [(String, String, String, String, String)] = [
            ("zh-Hans", "分享", "存储图像", "已存储", "无法存储图像"),
            ("zh-Hant", "分享", "儲存影像", "已儲存", "無法儲存影像"),
            ("en", "Share", "Save Image", "Saved", "Can't Save Image"),
        ]
        for (language, share, save, done, failed) in rows {
            L10n.use(language: language)
            XCTAssertEqual(S.share, share, language)
            XCTAssertEqual(ShareSheet.saveTitle(ShareSaveState.idle), save, language)
            XCTAssertEqual(ShareSheet.saveTitle(ShareSaveState.saving), save, language)
            XCTAssertEqual(ShareSheet.saveTitle(ShareSaveState.saved), done, language)
            XCTAssertEqual(ShareSheet.saveTitle(ShareSaveState.denied), failed, language)
            XCTAssertEqual(ShareSheet.saveTitle(ShareSaveState.failed), failed, language)
        }
        XCTAssertEqual(ShareSheet.saveIcon(ShareSaveState.idle), "square.and.arrow.down")
        XCTAssertEqual(ShareSheet.saveIcon(ShareSaveState.saved), "checkmark")
        XCTAssertEqual(ShareSheet.saveIcon(ShareSaveState.denied), "exclamationmark.triangle")
    }

    /// The sheet's item: the rendered image, its PNG and the sentence that reads it.
    @MainActor
    func testShareItem() throws {
        L10n.use(language: "zh-Hans")
        let request: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                           difficulty: Difficulty.preset(Preset.easy),
                                                           source: SeedSource.level(3))
        let puzzle: Puzzle = SamplePuzzles.classic(puzzle: SamplePuzzles.wikiPuzzle,
                                                   solution: SamplePuzzles.wikiSolution)
        var state: GameState = GameState(puzzle: puzzle)
        state.fillCorrect(Array(0..<81))
        let victory: VictoryFacts = VictoryFacts(seconds: 754, hints: 0, mistakes: 0, isNewBestTime: true,
                                                 hadBestTime: false, streak: nil, isNewBestStreak: false)
        let facts: ShareCardFacts = ShareCardFacts(state: state, request: request, facts: victory)
        let item: ShareCardItem = try XCTUnwrap(ShareCardItem.make(facts: facts, dark: false))
        XCTAssertEqual(Array(item.png.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        XCTAssertEqual(item.fileName, "数独-简单-3.png")
        XCTAssertEqual(item.summary, ShareCardRenderer.spokenSummary(facts))
        XCTAssertEqual(Int(item.image.size.width * item.image.scale), ShareCardRenderer.pixelWidth)
        XCTAssertEqual(Int(item.image.size.height * item.image.scale), ShareCardRenderer.pixelHeight)
    }
}
