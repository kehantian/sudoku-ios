import Foundation

enum TimeFormat {
    /// "mm:ss", or "h:mm:ss" from one hour on.
    static func clock(_ seconds: Int) -> String {
        let total = max(0, seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return "\(h):" + twoDigits(m) + ":" + twoDigits(s)
        }
        return twoDigits(m) + ":" + twoDigits(s)
    }

    private static func twoDigits(_ v: Int) -> String {
        return v < 10 ? "0\(v)" : "\(v)"
    }
}
