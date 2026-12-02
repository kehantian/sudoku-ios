import Foundation

/// Baked goldens for `GoldenLevelTests` (teach E0a).
///
/// Capture state: `baked` is false and both tables are empty. The tests then print every value as a
/// `[golden] ...` line and fail once at the end.
///
/// To bake, copy the lines from the Core job log (`logs-core` artifact, `swift-test.log`):
/// - every `[golden] sample <label> <payload>` line becomes one entry of `sampleLines`, the text after
///   `[golden] sample ` verbatim, e.g. "classic/easy/1 fp=0x0123456789abcdef level=1 solved=true counts=0,12,0,0,0,0,0 inBand=true"
///   (shape only, not a real value);
/// - every `[golden] rollup <mode>/<preset> hash=0x<16 hex>` line becomes one entry of `rollupLines`, the text
///   after `[golden] rollup ` verbatim;
/// - then set `baked` to true.
/// The Core log must contain exactly `[golden] sample-count 54` and `[golden] rollup-count 8`.
/// Never type, edit or guess a value by hand.
enum GoldenLevelData {
    static let baked: Bool = false

    /// "<label> fp=0x<16 hex> level=<n> solved=<bool> counts=<c1,c2,...> inBand=<bool>", one per sample.
    static let sampleLines: [String] = [
    ]

    /// "<mode>/<preset> hash=0x<16 hex>", one per (mode, preset).
    static let rollupLines: [String] = [
    ]
}
