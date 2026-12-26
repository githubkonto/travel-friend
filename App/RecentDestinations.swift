import Foundation
import Observation
import TravelCore

/// The latest destinations, newest first. Kept on the phone only.
@MainActor @Observable
final class RecentDestinations {
    static let limit = 20
    /// The same name this close is the same destination.
    private static let sameWithin = 100.0

    private(set) var stops: [Stop] {
        didSet { store.set(try? JSONEncoder().encode(stops), forKey: "recentDestinations") }
    }
    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults) {
        self.store = store
        stops = store.data(forKey: "recentDestinations").flatMap { try? JSONDecoder().decode([Stop].self, from: $0) } ?? []
    }

    func add(_ stop: Stop) {
        let others = stops.filter { $0.name != stop.name || $0.coordinate.distance(to: stop.coordinate) > Self.sameWithin }
        stops = Array(([stop] + others).prefix(Self.limit))
    }

    func remove(_ stop: Stop) { stops.removeAll { $0.id == stop.id } }

    func clear() { stops = [] }

    /// Those where every word is part of the name or the address.
    func matching(_ text: String) -> [Stop] {
        let words = text.split(separator: " ")
        return stops.filter { stop in words.allSatisfy { "\(stop.name) \(stop.detail)".localizedStandardContains($0) } }
    }
}
