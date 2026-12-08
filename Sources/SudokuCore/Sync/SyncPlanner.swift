import Foundation

// The pure planner (`SyncPlanner`, `SyncPlan`) joins this file in slice Y2b; `SyncUpload`'s initializer is
// fileprivate so that only the planner, in this file, can make an upload (invariant S1).

/// One document to write in step D of a pass (Y2 redesign §3.1): `merge(server copy read in step B, local)`,
/// encoded by `SyncDocuments.encode`, carrying the tag of that server copy (nil = there was none: insert-only).
public struct SyncUpload: Hashable, Sendable {
    public let document: SyncDocument

    fileprivate init(document: SyncDocument) {
        self.document = document
    }
}

/// Why a document was skipped whole in a pass: no local write and no upload (§3.3, §3.4).
public enum SyncSkip: String, Hashable, Sendable {
    /// The server copy has a newer `schema`, does not decode strictly, or holds a number outside §6.
    case unreadableServer
    /// The local side was not read completely (`SyncLocalDoc.unreadable`).
    case unreadableLocal
    /// The local value holds a number outside §6, or its payload would exceed the byte cap.
    case invalidLocal
    /// A save slot whose "ended" rule reads a document that was skipped in this pass (§3.4 prerequisite rule).
    case prerequisiteSkipped
}

/// What the app's exchange step (step C) hands back to the engine: the uploads of its plan and the skipped keys.
public struct SyncExchangeResult: Hashable, Sendable {
    public var uploads: [SyncUpload]
    /// By document key.
    public var skipped: [String: SyncSkip]

    public init(uploads: [SyncUpload] = [], skipped: [String: SyncSkip] = [:]) {
        self.uploads = uploads
        self.skipped = skipped
    }
}
