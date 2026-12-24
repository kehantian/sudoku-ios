import XCTest
import SwiftUI
import UIKit
import SudokuCore
@testable import Sudoku

/// Improvement plan C, slice S2: the 「存储图像」 state machine with a fake saver (Photos is never touched here), the
/// saver chosen per process, the shared file's name and the button texts. Share page background: the preview holds
/// nothing but the card's panel, and the exported image is still the full card.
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
                                         ("en", "Sudoku-Easy-3.png"), ("de", "Sudoku-Einfach-3.png"),
                                         ("fr", "Sudoku-Facile-3.png")]
        for (language, expected) in names {
            L10n.use(language: language)
            XCTAssertEqual(ShareFile.name(level), expected, language)
        }
    }

    /// The button texts in every language (catalog values).
    @MainActor
    func testButtonTexts() {
        let rows: [(String, String, String, String, String)] = [
            ("zh-Hans", "分享", "存储图像", "已存储", "无法存储图像"),
            ("zh-Hant", "分享", "儲存影像", "已儲存", "無法儲存影像"),
            ("en", "Share", "Save Image", "Saved", "Can't Save Image"),
            ("de", "Teilen", "Bild sichern", "Gesichert", "Bild nicht gesichert"),
            ("fr", "Partager", "Enregistrer l’image", "Enregistrée", "Image non enregistrée"),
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

    // MARK: - Preview

    /// A finished level 1 (简单) of each mode.
    private static func factsOfEachMode() -> [ShareCardFacts] {
        let puzzles: [Puzzle] = [
            SamplePuzzles.classic(puzzle: SamplePuzzles.wikiPuzzle, solution: SamplePuzzles.wikiSolution),
            SamplePuzzles.killerFixture,
            MineSamplePuzzles.fixturePuzzle,
        ]
        let victory: VictoryFacts = VictoryFacts(seconds: 754, hints: 0, mistakes: 0, isNewBestTime: true,
                                                 hadBestTime: false, streak: nil, isNewBestStreak: false)
        return puzzles.map { (puzzle: Puzzle) -> ShareCardFacts in
            var state: GameState = GameState(puzzle: puzzle)
            state.fillCorrect(Array(0..<81))
            let request: GenerationRequest = GenerationRequest(mode: puzzle.mode,
                                                               difficulty: Difficulty.preset(Preset.easy),
                                                               source: SeedSource.level(1))
            return ShareCardFacts(state: state, request: request, facts: victory)
        }
    }

    /// The image redrawn as sRGB RGBA8 (row 0 = top); nil if it cannot be drawn.
    private static func rgba(_ image: CGImage) -> [UInt8]? {
        let width: Int = image.width
        let height: Int = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes: [UInt8] = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? bytes : nil
    }

    /// The preview's pixels that must be bare panel: the outer 6 px ring and the four 72 × 72 px corners, as far as
    /// `ShareCardPanelShape` shows them. The card draws nothing there: its rows start 10.5 px below the cut's top (and
    /// end as far above its bottom), its board 82.5 px from the cut's sides.
    @MainActor
    private static func edgePixels(width: Int, height: Int) -> [(x: Int, y: Int)] {
        let ring: Int = 6
        let corner: Int = 72
        let outline: CGPath = ShareCardPanelShape().path(in: CGRect(x: 0, y: 0, width: width, height: height)).cgPath
        var found: [(x: Int, y: Int)] = []
        for y in 0..<height {
            let fromEdgeY: Int = min(y, height - 1 - y)
            for x in 0..<width {
                let fromEdgeX: Int = min(x, width - 1 - x)
                let checked: Bool = min(fromEdgeX, fromEdgeY) < ring || max(fromEdgeX, fromEdgeY) < corner
                if checked && outline.contains(CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)) {
                    found.append((x: x, y: y))
                }
            }
        }
        return found
    }

    /// The preview is the panel only, 1002 × 1272 px: along its visible edge every pixel is the panel's colour, so
    /// neither the card's mesh nor an antialiased mix with it can show as a seam on the share page.
    @MainActor
    func testPreviewHoldsNoMeshPixels() throws {
        L10n.use(language: "zh-Hans")
        let width: Int = 1002
        let height: Int = 1272
        let edge: [(x: Int, y: Int)] = ShareSheetTests.edgePixels(width: width, height: height)
        XCTAssertGreaterThan(edge.count, 35_000, "about 40,000 pixels are checked")
        for facts in ShareSheetTests.factsOfEachMode() {
            for dark in [false, true] {
                let what: String = "\(facts.mode.rawValue) dark=\(dark)"
                let item: ShareCardItem = try XCTUnwrap(ShareCardItem.make(facts: facts, dark: dark), what)
                let cut: CGImage = try XCTUnwrap(item.preview.cgImage, what)
                XCTAssertEqual(cut.width, width, what)
                XCTAssertEqual(cut.height, height, what)
                if cut.width != width || cut.height != height { continue }
                XCTAssertEqual(item.preview.scale, item.image.scale, what)

                var red: CGFloat = 0
                var green: CGFloat = 0
                var blue: CGFloat = 0
                var alpha: CGFloat = 0
                let panel: UIColor = UIColor(ShareCardPalette(dark: dark).panel)
                let readable: Bool = panel.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
                XCTAssertTrue(readable, what)
                let want: [Double] = [Double(red) * 255, Double(green) * 255, Double(blue) * 255]

                let bytes: [UInt8] = try XCTUnwrap(ShareSheetTests.rgba(cut), what)
                var wrong: Int = 0
                var first: String = ""
                for pixel in edge {
                    let o: Int = (pixel.y * width + pixel.x) * 4
                    var off: Double = 0
                    for channel in 0..<3 {
                        off = max(off, abs(Double(bytes[o + channel]) - want[channel]))
                    }
                    if off > 2 {
                        if wrong == 0 {
                            first = "(\(pixel.x), \(pixel.y)) is \(bytes[o]), \(bytes[o + 1]), \(bytes[o + 2])"
                        }
                        wrong += 1
                    }
                }
                XCTAssertEqual(wrong, 0, what + ": edge pixels that are not the panel's colour \(want), first " + first)
            }
        }
    }

    /// The share page's preview changes nothing about what is shared and stored: `image` is the full card and `png` is
    /// that image. The page's background gets the card's own mode and appearance.
    @MainActor
    func testExportIsStillTheFullCard() throws {
        L10n.use(language: "zh-Hans")
        for facts in ShareSheetTests.factsOfEachMode() {
            for dark in [false, true] {
                let what: String = "\(facts.mode.rawValue) dark=\(dark)"
                let item: ShareCardItem = try XCTUnwrap(ShareCardItem.make(facts: facts, dark: dark), what)
                XCTAssertEqual(item.image.cgImage?.width, 1080, what)
                XCTAssertEqual(item.image.cgImage?.height, 1350, what)
                XCTAssertEqual(item.png, item.image.pngData(), what)
                XCTAssertEqual(item.mode, facts.mode, what)
                XCTAssertEqual(item.dark, dark, what)
            }
        }
    }

    // MARK: - Prepared ahead of the tap (polish P11, C4)

    /// The card made after the celebration is the one a tap would have made: the same pixels, the same bytes, and `png`
    /// is still `image`.
    @MainActor
    func testPreparedItemIsTheItemOfATap() async throws {
        L10n.use(language: "zh-Hans")
        for facts in ShareSheetTests.factsOfEachMode() {
            for dark in [false, true] {
                let what: String = "\(facts.mode.rawValue) dark=\(dark)"
                let made: ShareCardItem = try XCTUnwrap(ShareCardItem.make(facts: facts, dark: dark), what)
                let card: PreparedShareCard = PreparedShareCard(pause: { (_: Double) in })
                await card.prepare(facts: facts, dark: dark)
                let prepared: ShareCardItem = try XCTUnwrap(card.item(dark: dark), what)
                XCTAssertEqual(card.take(facts: facts, dark: dark)?.id, prepared.id, what + ": the tap opens it")
                XCTAssertEqual(prepared.png, prepared.image.pngData(), what)
                XCTAssertEqual(prepared.png, made.png, what)
                XCTAssertEqual(prepared.preview.pngData(), made.preview.pngData(), what)
                XCTAssertEqual(prepared.mode, made.mode, what)
                XCTAssertEqual(prepared.dark, dark, what)
                XCTAssertEqual(prepared.summary, made.summary, what)
                XCTAssertEqual(prepared.fileName, made.fileName, what)
            }
        }
    }

    /// A prepared card serves taps in its own appearance only, and goes when the appearance changes.
    @MainActor
    func testPreparedCardIsDroppedOnAnAppearanceChange() throws {
        L10n.use(language: "zh-Hans")
        let facts: ShareCardFacts = try XCTUnwrap(ShareSheetTests.factsOfEachMode().first)
        let light: ShareCardItem = try XCTUnwrap(ShareCardItem.make(facts: facts, dark: false))
        let prepared: PreparedShareCard = PreparedShareCard()
        XCTAssertNil(prepared.item(dark: false), "nothing yet: the tap makes it")

        prepared.keep(light)
        XCTAssertEqual(prepared.item(dark: false)?.id, light.id)
        XCTAssertEqual(prepared.item(dark: false)?.id, light.id, "the page can be opened again")
        XCTAssertNil(prepared.item(dark: true), "never a light card on a dark page")
        prepared.appearance(dark: false)
        XCTAssertEqual(prepared.item(dark: false)?.id, light.id, "the same appearance keeps it")

        prepared.appearance(dark: true)
        XCTAssertNil(prepared.item(dark: true))
        prepared.appearance(dark: false)
        XCTAssertNil(prepared.item(dark: false), "dropped, not only hidden")
    }

    /// Never while something moves or the app is not in front.
    func testCardIsPreparedAfterTheCelebration() {
        XCTAssertTrue(PreparedShareCard.isDue(settled: true, confetti: false, active: true))
        XCTAssertFalse(PreparedShareCard.isDue(settled: false, confetti: false, active: true))
        XCTAssertFalse(PreparedShareCard.isDue(settled: true, confetti: true, active: true))
        XCTAssertFalse(PreparedShareCard.isDue(settled: true, confetti: false, active: false))
    }

    /// What a preparation with a fake renderer and encoder did, and the card its tap got.
    @MainActor
    private final class Making {
        var card: PreparedShareCard?
        var renders: Int = 0
        var encodings: Int = 0
        var tapped: ShareCardItem?
    }

    @MainActor
    private static func picture() -> UIImage {
        return UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { (context: UIGraphicsImageRendererContext) in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
    }

    /// A tap on 「分享」 while the card is still being made (`test20` tapped and no page came). The tap has its card at
    /// once, and the preparation then neither renders nor replaces anything behind the opening page. So the card is
    /// rendered once, whether the tap came in the pause or during the encoding.
    @MainActor
    func testTapDuringThePreparationGetsTheCardAndEndsIt() async throws {
        L10n.use(language: "zh-Hans")
        let facts: ShareCardFacts = try XCTUnwrap(ShareSheetTests.factsOfEachMode().first)
        for encoding in [false, true] {
            let what: String = encoding ? "tap while the PNG is encoded" : "tap in the pause"
            let making: Making = Making()
            let tap: @MainActor () -> Void = {
                making.tapped = making.card?.take(facts: facts, dark: false)
            }
            let card: PreparedShareCard = PreparedShareCard(pause: { (_: Double) in
                if !encoding { tap() }
            }, render: { (_: ShareCardFacts, _: Bool) -> UIImage? in
                making.renders += 1
                return ShareSheetTests.picture()
            }, encode: { (image: UIImage) -> Data? in
                making.encodings += 1
                if encoding { tap() }
                return image.pngData()
            })
            making.card = card
            await card.prepare(facts: facts, dark: false)

            let tapped: ShareCardItem = try XCTUnwrap(making.tapped, what + ": the tap got no card")
            XCTAssertEqual(tapped.png, tapped.image.pngData(), what)
            XCTAssertEqual(making.renders, 1, what)
            XCTAssertEqual(making.encodings, encoding ? 1 : 0, what)
            XCTAssertEqual(card.item(dark: false)?.id, tapped.id, what + ": the late card replaced the open one")
            XCTAssertEqual(card.take(facts: facts, dark: false)?.id, tapped.id, what + ": the next tap opens it again")
            await card.prepare(facts: facts, dark: false)
            XCTAssertEqual(making.renders, 1, what + ": nothing is left to prepare")
        }
    }

    /// A preparation that could not render leaves the tap to try again, and a tap that got nothing does not block the
    /// next one.
    @MainActor
    func testTapTriesAgainAfterAFailedRendering() async throws {
        L10n.use(language: "zh-Hans")
        let facts: ShareCardFacts = try XCTUnwrap(ShareSheetTests.factsOfEachMode().first)
        let making: Making = Making()
        let card: PreparedShareCard = PreparedShareCard(pause: { (_: Double) in }, render: {
            (_: ShareCardFacts, _: Bool) -> UIImage? in
            making.renders += 1
            return making.renders < 3 ? nil : ShareSheetTests.picture()
        })
        await card.prepare(facts: facts, dark: false)
        XCTAssertNil(card.item(dark: false))
        XCTAssertNil(card.take(facts: facts, dark: false))
        XCTAssertNotNil(card.take(facts: facts, dark: false))
        XCTAssertEqual(making.renders, 3)
    }

    /// The appearance changes while the PNG is encoded: the light card that comes back late is not kept, and the dark
    /// one is made from a picture of its own.
    @MainActor
    func testAppearanceChangeDuringTheEncoding() async throws {
        L10n.use(language: "zh-Hans")
        let facts: ShareCardFacts = try XCTUnwrap(ShareSheetTests.factsOfEachMode().first)
        let making: Making = Making()
        let card: PreparedShareCard = PreparedShareCard(pause: { (_: Double) in }, render: {
            (_: ShareCardFacts, _: Bool) -> UIImage? in
            making.renders += 1
            return ShareSheetTests.picture()
        }, encode: { (image: UIImage) -> Data? in
            making.encodings += 1
            if making.encodings == 1 {
                await making.card?.prepare(facts: facts, dark: true)
            }
            return image.pngData()
        })
        making.card = card
        await card.prepare(facts: facts, dark: false)
        XCTAssertNil(card.item(dark: false))
        XCTAssertEqual(card.item(dark: true)?.dark, true)
        XCTAssertEqual(making.renders, 2)
    }

    /// An image that cannot be cut gives nil (`ShareCardItem.make` then shows the full image), never a crash.
    @MainActor
    func testPreviewOfAnEmptyImageIsNil() {
        XCTAssertNil(ShareCardPreview.image(from: UIImage()))
    }
}
