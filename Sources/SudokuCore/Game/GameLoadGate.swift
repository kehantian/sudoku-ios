import Foundation

/// Decides whether a finished off-main game load may still be applied (fix-review H1).
///
/// Every load takes a ticket with `begin()`; a later `begin()` supersedes every earlier ticket. When the generation
/// returns, the app calls `commit(_:isCancelled:ownsDestination:_:)`: the `apply` closure (record the replaced game as
/// abandoned, save the new game, show it) runs only if the load was not cancelled, its ticket is still the newest,
/// and its destination is still the active one. A cancelled or superseded load changes nothing.
public struct GameLoadGate: Hashable, Sendable {
    /// Ticket of one load.
    public struct Ticket: Hashable, Sendable {
        public let serial: Int
    }

    /// Serial of the newest ticket (0 = none issued yet).
    public private(set) var latest: Int

    public init() {
        self.latest = 0
    }

    /// A new ticket; every earlier ticket is superseded from now on.
    public mutating func begin() -> Ticket {
        latest += 1
        return Ticket(serial: latest)
    }

    /// True when `ticket` is still the newest one.
    public func isCurrent(_ ticket: Ticket) -> Bool {
        return ticket.serial == latest
    }

    /// True when a load holding `ticket` may apply its result.
    public func mayCommit(_ ticket: Ticket, isCancelled: Bool, ownsDestination: Bool) -> Bool {
        return !isCancelled && ownsDestination && isCurrent(ticket)
    }

    /// Runs `apply` only if `mayCommit`; returns whether it ran.
    @discardableResult
    public func commit(_ ticket: Ticket, isCancelled: Bool, ownsDestination: Bool,
                       _ apply: () throws -> Void) rethrows -> Bool {
        guard mayCommit(ticket, isCancelled: isCancelled, ownsDestination: ownsDestination) else { return false }
        try apply()
        return true
    }
}
