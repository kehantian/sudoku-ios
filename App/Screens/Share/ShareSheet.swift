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
        return ShareCardItem(image: image, png: png, preview: ShareCardPreview.image(from: image) ?? image,
                             mode: facts.mode, dark: dark, summary: ShareCardRenderer.spokenSummary(facts),
                             fileName: ShareFile.name(facts.request))
    }
}

extension EnvironmentValues {
    /// The Dynamic Type size captured by GameView before applying its cap.
    @Entry var shareSheetDynamicTypeSize: DynamicTypeSize? = nil
}

/// The share page (improvement plan C, slice S2; KT's K8 decision): the rendered card's panel, scaled to fit, and two
/// buttons: 「分享」 (the system share sheet, the PNG only) and 「存储图像」 (adds the PNG to Photos with
/// add-only access). No caption, no options. The result of 「存储图像」 shows on that button for a moment
/// (「已存储」 / 「无法存储图像」). A ✕ closes the sheet, as on the lesson sheet.
///
/// The mode's mesh fills the whole sheet and the panel lies directly on it, so there is no seam around the preview;
/// the shared and stored image keeps its own mesh frame.
struct ShareSheet: View {
    let item: ShareCardItem
    /// False in UI tests without `-uitest-motion 1` and with VoiceOver (the victory screen's switch); Reduce Motion
    /// is read here.
    let motion: Bool
    let close: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.shareSheetDynamicTypeSize) private var shareSheetDynamicTypeSize
    @State private var saving: ShareSaveModel

    init(item: ShareCardItem, saver: PhotoSaver, motion: Bool, close: @escaping () -> Void) {
        self.item = item
        self.motion = motion
        self.close = close
        _saving = State(initialValue: ShareSaveModel(saver: saver))
    }

    var body: some View {
        let size = shareSheetDynamicTypeSize ?? dynamicTypeSize
        return Group {
            if size.isAccessibilitySize {
                ViewThatFits(in: .vertical) {
                    content
                    ScrollView {
                        content
                    }
                }
            } else {
                content
            }
        }
        .dynamicTypeSize(size)
        .onChange(of: saving.state) { _, state in
            announce(state)
        }
        .environment(\.colorScheme, scheme)
        .presentationBackground {
            PageBackground(mode: item.mode, style: BackgroundStyle.home)
                .environment(\.colorScheme, scheme)
                .accessibilityHidden(true)
        }
    }

    /// The appearance the card was rendered in. The page keeps it even if the system switches while the sheet is
    /// open: the image cannot change with it.
    private var scheme: ColorScheme {
        return item.dark ? ColorScheme.dark : ColorScheme.light
    }

    private var content: some View {
        VStack(spacing: 16) {
            HStack {
                Spacer(minLength: 0)
                closeButton
            }
            card
            buttons
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 20)
    }

    private var closeButton: some View {
        Button {
            close()
        } label: {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(S.explainClose)
        .accessibilityIdentifier("share_close")
    }

    /// The panel of the rendered image (not a live view): one element, as large as the panel, whose label reads the
    /// card. No shadow and no border: either would draw a frame on the mesh.
    private var card: some View {
        Image(uiImage: item.preview)
            .resizable()
            .aspectRatio(contentMode: ContentMode.fit)
            .clipShape(ShareCardPanelShape())
            .accessibilityLabel(Text(verbatim: item.summary))
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("share_card")
            .frame(maxWidth: 420, maxHeight: .infinity)
    }

    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                shareButton
                saveButton
            }
            VStack(spacing: 12) {
                shareButton
                saveButton
            }
        }
        .frame(maxWidth: 420)
    }

    private var shareButton: some View {
        ShareLink(item: SharePNG(data: item.png, fileName: item.fileName),
                  preview: SharePreview(item.summary, image: Image(uiImage: item.image))) {
            actionLabel(S.share, systemImage: "square.and.arrow.up")
        }
        .primaryGlassButton()
        .accessibilityIdentifier("share_send")
    }

    private var saveButton: some View {
        let state: ShareSaveState = saving.state
        return Button {
            store()
        } label: {
            actionLabel(ShareSheet.saveTitle(state), systemImage: ShareSheet.saveIcon(state))
        }
        .secondaryGlassButton()
        .allowsHitTesting(state == ShareSaveState.idle)
        .animation(animates ? Animation.easeOut(duration: 0.2) : nil, value: state)
        .accessibilityIdentifier("share_save")
    }

    private func actionLabel(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.headline)
            .lineLimit(nil)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    /// The label change of 「存储图像」 fades only with motion on; otherwise it switches at once.
    private var animates: Bool {
        return motion && !reduceMotion
    }

    private func store() {
        let model: ShareSaveModel = saving
        let png: Data = item.png
        let fileName: String = item.fileName
        Task {
            await model.save(png: png, fileName: fileName)
        }
    }

    private func announce(_ state: ShareSaveState) {
        guard state == ShareSaveState.saved || state == ShareSaveState.denied || state == ShareSaveState.failed else {
            return
        }
        UIAccessibility.post(notification: UIAccessibility.Notification.announcement,
                             argument: ShareSheet.saveTitle(state))
    }

    static func saveTitle(_ state: ShareSaveState) -> String {
        switch state {
        case .idle, .saving:
            return S.saveImage
        case .saved:
            return S.imageSaved
        case .denied, .failed:
            return S.imageSaveFailed
        }
    }

    static func saveIcon(_ state: ShareSaveState) -> String {
        switch state {
        case .idle, .saving:
            return "square.and.arrow.down"
        case .saved:
            return "checkmark"
        case .denied, .failed:
            return "exclamationmark.triangle"
        }
    }
}
