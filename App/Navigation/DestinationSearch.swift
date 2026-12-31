import Foundation
import TravelCore

struct SearchHit: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var detail: String
}

/// Finds destinations by what the user writes, and where saved addresses are.
protocol DestinationSearch: Sendable {
    func suggestions(for text: String, near: Coordinate?) async throws -> [SearchHit]
    /// nil when the place of a hit is not known.
    func stop(for hit: SearchHit) async throws -> Stop?
    /// Where a saved address is, or nil when only something similar is known.
    func coordinate(of address: PostalAddress) async throws -> Coordinate?
}
