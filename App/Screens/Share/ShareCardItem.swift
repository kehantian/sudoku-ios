import SwiftUI
import UIKit
import UniformTypeIdentifiers
import SudokuCore

/// What is shared: the card's PNG and nothing else (no text, no link). The file name is like 「数独-简单-3.png」.
struct SharePNG: Transferable {
    let data: Data
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: UTType.png) { (item: SharePNG) -> Data in
            return item.data
        }
        .suggestedFileName { (item: SharePNG) -> String? in
            return item.fileName
        }
    }
}

/// The share card's file name, from `S` texts only: the app name and the game title, joined by hyphens.
enum ShareFile {
    static func name(_ request: GenerationRequest) -> String {
        return name(parts: [S.appTitle, S.gameTitle(request)])
    }

    /// Letters and digits of every part (anything else separates words), joined by "-", plus ".png":
    /// ["数独", "简单 · 3"] → 「数独-简单-3.png」. "sudoku.png" if nothing is left.
    static func name(parts: [String]) -> String {
        var words: [String] = []
        for part in parts {
            let pieces: [String] = part.components(separatedBy: CharacterSet.alphanumerics.inverted)
            for piece in pieces where !piece.isEmpty {
                words.append(piece)
            }
        }
        if words.isEmpty {
            return "sudoku.png"
        }
        return words.joined(separator: "-") + ".png"
    }
}

/// One rendered share card: `image` / `png` is the full card, which is shared and stored; the sheet shows `preview`,
/// the panel cut out of that same image.
struct ShareCardItem: Identifiable {
    let id: UUID = UUID()
    let image: UIImage
    let png: Data
    /// `ShareCardPreview.image` of `image` (the full image if it could not be cut).
    let preview: UIImage
    /// The game's mode and the appearance the card was rendered in: the share page's background follows both.
    let mode: GameMode
    let dark: Bool
    /// `ShareCardRenderer.spokenSummary`: the preview's accessibility label and the `SharePreview` title.
    let summary: String
    let fileName: String

    /// Renders the card of a finished game once; nil if the system could not render or encode it.
    @MainActor
    static func make(facts: ShareCardFacts, dark: Bool) -> ShareCardItem? {
        guard let image = ShareCardRenderer.image(facts: facts, dark: dark), let png = image.pngData() else {
            return nil
        }
        return ShareCardItem.item(image: image, png: png, facts: facts, dark: dark)
    }

    /// The item of a rendered card and its PNG.
    static func item(image: UIImage, png: Data, facts: ShareCardFacts, dark: Bool) -> ShareCardItem {
        return ShareCardItem(image: image, png: png, preview: ShareCardPreview.image(from: image) ?? image,
                             mode: facts.mode, dark: dark, summary: ShareCardRenderer.spokenSummary(facts),
                             fileName: ShareFile.name(facts.request))
    }
}

/// The share card a victory screen holds ready for a tap on 「分享」 (polish P11, C4). It is made after the celebration:
/// rendered, which only the main thread can do, then encoded off the main thread, the slower half. A card belongs to one
/// appearance; in the other one there is none until it has been made again.
///
/// A tap does not wait for a preparation and does not run beside one. `take` answers at once and ends it, so while the
/// share page opens nothing is rendered behind it. The victory screen keeps this object in its state but does not
/// observe it: a preparation never makes that screen draw again, neither under a finger nor under the opening page.
@MainActor
final class PreparedShareCard {
    /// Pause between the end of the celebration and the rendering, so the two never share a frame.
    static let rest: Double = 0.3

    /// Waits the given seconds (tests pass their own, as for the two below).
    private let pause: @MainActor (Double) async -> Void
    /// The card's picture in the light or the dark appearance.
    private let render: @MainActor (ShareCardFacts, Bool) -> UIImage?
    /// The PNG of a picture, made off the main thread.
    private let encode: @MainActor (UIImage) async -> Data?

    private var card: ShareCardItem? = nil
    /// The picture of a card whose PNG is not there yet.
    private var picture: (image: UIImage, dark: Bool)? = nil
    /// +1 per preparation and per tap. A preparation goes on only while the number is still its own.
    private var serial: Int = 0

    init(pause: @escaping @MainActor (Double) async -> Void = PreparedShareCard.sleep,
         render: @escaping @MainActor (ShareCardFacts, Bool) -> UIImage? = PreparedShareCard.rendered,
         encode: @escaping @MainActor (UIImage) async -> Data? = PreparedShareCard.encoded) {
        self.pause = pause
        self.render = render
        self.encode = encode
    }

    static func sleep(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    static func rendered(_ facts: ShareCardFacts, dark: Bool) -> UIImage? {
        return ShareCardRenderer.image(facts: facts, dark: dark)
    }

    static func encoded(_ image: UIImage) async -> Data? {
        return await Task.detached(priority: TaskPriority.utility) { () -> Data? in
            return image.pngData()
        }.value
    }

    /// Time to make the card: nothing moves on the victory screen any more, and the app is in front.
    nonisolated static func isDue(settled: Bool, confetti: Bool, active: Bool) -> Bool {
        return settled && !confetti && active
    }

    /// The card that is ready in this appearance; nil = none yet.
    func item(dark: Bool) -> ShareCardItem? {
        guard let ready = card, ready.dark == dark else { return nil }
        return ready
    }

    func keep(_ item: ShareCardItem?) {
        card = item
        picture = nil
    }

    /// The app now shows this appearance: a card of the other one goes.
    func appearance(dark: Bool) {
        if item(dark: dark) == nil {
            card = nil
        }
        if let started = picture, started.dark != dark {
            picture = nil
        }
    }

    /// Makes the card ahead of the tap. A tap (`take`), a newer preparation or a cancelled task ends it: what it has not
    /// begun is left out, what comes back late is dropped.
    func prepare(facts: ShareCardFacts, dark: Bool) async {
        appearance(dark: dark)
        guard card == nil else { return }
        serial &+= 1
        let own: Int = serial
        await pause(PreparedShareCard.rest)
        guard goesOn(own), let image = picture?.image ?? render(facts, dark) else { return }
        picture = (image: image, dark: dark)
        let png: Data? = await encode(image)
        guard goesOn(own) else { return }
        keep(png.map { (data: Data) -> ShareCardItem in
            ShareCardItem.item(image: image, png: data, facts: facts, dark: dark)
        })
    }

    private func goesOn(_ own: Int) -> Bool {
        return own == serial && !Task.isCancelled
    }

    /// The card for a tap, at once: the one that is ready; else the picture of the preparation, encoded here; else one
    /// made from the start. It stays ready for the next tap. nil only if the system can neither render nor encode it.
    func take(facts: ShareCardFacts, dark: Bool) -> ShareCardItem? {
        serial &+= 1
        appearance(dark: dark)
        if card == nil {
            let started: ShareCardItem? = made(picture?.image, facts: facts, dark: dark)
            keep(started ?? made(render(facts, dark), facts: facts, dark: dark))
        }
        return card
    }

    private func made(_ image: UIImage?, facts: ShareCardFacts, dark: Bool) -> ShareCardItem? {
        guard let image = image, let png = image.pngData() else { return nil }
        return ShareCardItem.item(image: image, png: png, facts: facts, dark: dark)
    }
}
