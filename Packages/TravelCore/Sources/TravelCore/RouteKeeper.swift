import Foundation

/// Keeps track of which route is being followed. After a new route the navigation engine sometimes puts the old one back for a
/// few seconds, with distances from the new route but turns from the old.
public struct RouteKeeper<ID: Hashable & Sendable>: Sendable {
    public enum Answer: Sendable, Equatable {
        /// Belongs to the route being followed.
        case current
        /// Names the old route, but its distances are those of the route being followed.
        case onlyDistances
        /// Belongs to another route.
        case other
    }

    public private(set) var current: ID?
    private var replaced: ID?
    private var followedSince: TimeInterval?

    public init() {}

    /// The engine's list of routes is always right.
    /// - Returns: True when this is another route than before.
    public mutating func follow(_ id: ID) -> Bool {
        guard id != current else { return false }
        replaced = current
        current = id
        followedSince = nil
        return true
    }

    public mutating func progress(on id: ID, now: TimeInterval) -> Answer {
        if id == current {
            followedSince = followedSince ?? now
            return .current
        }
        // Right at the change, an answer about the old route may still be on its way.
        guard id == replaced, let followedSince, now - followedSince > 0.9 else { return .other }
        return .onlyDistances
    }

    public mutating func reset() { self = RouteKeeper() }
}
