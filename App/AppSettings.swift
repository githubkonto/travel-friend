import Foundation
import Observation
import TravelCore

@MainActor @Observable
final class AppSettings {
    static let maximumUpcomingTurns = 5

    /// How many coming turns to list with time. 0 turns the list off.
    var upcomingTurns: Int { didSet { store.set(upcomingTurns, forKey: "upcomingTurns") } }
    var categories: Set<PlaceCategory> { didSet { store.set(categories.map(\.rawValue).sorted(), forKey: "categories") } }
    var liveSuggestions: Bool { didSet { store.set(liveSuggestions, forKey: "liveSuggestions") } }
    var voice: Bool { didSet { store.set(voice, forKey: "voice") } }
    var spokenSuggestions: Bool { didSet { store.set(spokenSuggestions, forKey: "spokenSuggestions") } }

    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        upcomingTurns = min(max(store.integer(forKey: "upcomingTurns"), 0), Self.maximumUpcomingTurns)
        categories = (store.stringArray(forKey: "categories")).map { Set($0.compactMap(PlaceCategory.init)) } ?? Set(PlaceCategory.allCases)
        liveSuggestions = store.object(forKey: "liveSuggestions") as? Bool ?? true
        voice = store.object(forKey: "voice") as? Bool ?? true
        spokenSuggestions = store.bool(forKey: "spokenSuggestions")
    }
}
