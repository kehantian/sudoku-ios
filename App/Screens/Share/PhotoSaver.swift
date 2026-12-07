import Foundation
import Observation
import Photos

/// How one 「存储图像」 attempt ended.
enum PhotoSaveResult: Equatable, Sendable {
    case saved
    /// The player (or a restriction) does not allow adding to Photos.
    case denied
    /// Photos refused the change.
    case failed
}

/// Writes the share card's PNG to Photos (improvement plan C, slice S2, KT's K8 decision: a separate 「存储图像」
/// button). A value with a closure, so tests drive `ShareSaveModel` with a fake and UI tests never reach Photos.
///
/// The app only ever ADDS one image when the player taps 「存储图像」: add-only access
/// (`NSPhotoLibraryAddUsageDescription`), never a read, never `NSPhotoLibraryUsageDescription`.
struct PhotoSaver {
    enum Kind: Equatable {
        /// The real Photos library.
        case photos
        /// Answers `.saved` without touching Photos (UI tests, hosted unit tests).
        case stub
    }

    let kind: Kind
    /// PNG data and its file name → how it ended. Never throws.
    let save: (Data, String) async -> PhotoSaveResult

    /// The saver of this process: the stub in UI tests (`-uitest…`) and under XCTest, Photos otherwise.
    static func make(isUITest: Bool, isXCTest: Bool = PhotoSaver.isXCTest) -> PhotoSaver {
        if isUITest || isXCTest {
            return PhotoSaver.stub
        }
        return PhotoSaver.photos
    }

    /// Hosted unit tests run inside the app: XCTest sets this variable in the host process.
    static var isXCTest: Bool {
        return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    static let stub: PhotoSaver = PhotoSaver(kind: Kind.stub, save: { (_: Data, _: String) -> PhotoSaveResult in
        return PhotoSaveResult.saved
    })

    static let photos: PhotoSaver = PhotoSaver(kind: Kind.photos, save: { (png: Data, fileName: String) in
        return await PhotoLibraryWriter.save(png: png, fileName: fileName)
    })
}

/// The only code of the app that talks to Photos.
enum PhotoLibraryWriter {
    /// Asks for add-only access (the system prompt appears the first time only), then adds the PNG as one new
    /// photo, bytes unchanged. Not isolated to the main actor: Photos runs the change block on its own queue.
    nonisolated static func save(png: Data, fileName: String) async -> PhotoSaveResult {
        let status: PHAuthorizationStatus = await PHPhotoLibrary.requestAuthorization(for: PHAccessLevel.addOnly)
        guard status == PHAuthorizationStatus.authorized || status == PHAuthorizationStatus.limited else {
            return PhotoSaveResult.denied
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request: PHAssetCreationRequest = PHAssetCreationRequest.forAsset()
                let options: PHAssetResourceCreationOptions = PHAssetResourceCreationOptions()
                options.originalFilename = fileName
                request.addResource(with: PHAssetResourceType.photo, data: png, options: options)
            }
            return PhotoSaveResult.saved
        } catch {
            return PhotoSaveResult.failed
        }
    }
}

/// What the 「存储图像」 button shows.
enum ShareSaveState: Equatable, Sendable {
    /// 「存储图像」, ready.
    case idle
    /// Waiting for the permission prompt or for Photos.
    case saving
    /// 「已存储」 for `ShareSaveModel.savedSeconds`.
    case saved
    /// 「无法存储图像」 for `ShareSaveModel.messageSeconds`: no permission.
    case denied
    /// 「无法存储图像」 for `ShareSaveModel.messageSeconds`: Photos refused.
    case failed
}

/// State machine of the 「存储图像」 button: idle → saving → saved / denied / failed → idle. The result shows on
/// the button itself for a moment and then goes back; nothing blocks, nothing else opens.
@MainActor
@Observable
final class ShareSaveModel {
    /// How long 「已存储」 stays.
    static let savedSeconds: Double = 1.5
    /// How long 「无法存储图像」 stays.
    static let messageSeconds: Double = 2.5

    private(set) var state: ShareSaveState = ShareSaveState.idle

    @ObservationIgnored private let saver: PhotoSaver
    /// Waits the given seconds (tests pass their own).
    @ObservationIgnored private let pause: @MainActor (Double) async -> Void

    init(saver: PhotoSaver, pause: @escaping @MainActor (Double) async -> Void = ShareSaveModel.sleep) {
        self.saver = saver
        self.pause = pause
    }

    static func sleep(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    /// One tap on 「存储图像」. Ignored unless idle (a second tap while saving or while the result shows does nothing).
    func save(png: Data, fileName: String) async {
        guard state == ShareSaveState.idle else { return }
        state = ShareSaveState.saving
        let result: PhotoSaveResult = await saver.save(png, fileName)
        state = ShareSaveModel.shown(result)
        await pause(ShareSaveModel.seconds(state))
        state = ShareSaveState.idle
    }

    static func shown(_ result: PhotoSaveResult) -> ShareSaveState {
        switch result {
        case .saved:
            return ShareSaveState.saved
        case .denied:
            return ShareSaveState.denied
        case .failed:
            return ShareSaveState.failed
        }
    }

    /// How long a result stays on the button (0 for the states that are not results).
    static func seconds(_ state: ShareSaveState) -> Double {
        switch state {
        case .saved:
            return ShareSaveModel.savedSeconds
        case .denied, .failed:
            return ShareSaveModel.messageSeconds
        case .idle, .saving:
            return 0
        }
    }
}
