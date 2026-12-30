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

    var roadWarnings: Bool { didSet { store.set(roadWarnings, forKey: "roadWarnings") } }
    var speedCameraWarnings: Bool { didSet { store.set(speedCameraWarnings, forKey: "speedCameraWarnings") } }
    /// A short sound when driving too fast towards a speed camera, also with the voice off.
    var speedSignal: Bool { didSet { store.set(speedSignal, forKey: "speedSignal") } }
    var spokenWarnings: Bool { didSet { store.set(spokenWarnings, forKey: "spokenWarnings") } }
    var cameraPictures: CameraPictures { didSet { store.set(cameraPictures.rawValue, forKey: "cameraPictures") } }

    /// When to show pictures from road cameras: at every camera, or only where the road may be difficult.
    enum CameraPictures: String { case always, whenNeeded }

    let recents: RecentDestinations

    /// For the trip log.
    var logged: [String: Any?] {
        ["upcomingTurns": upcomingTurns, "categories": categories.map(\.rawValue).sorted(), "liveSuggestions": liveSuggestions, "voice": voice,
         "spokenSuggestions": spokenSuggestions, "roadWarnings": roadWarnings, "speedCameraWarnings": speedCameraWarnings,
         "speedSignal": speedSignal, "spokenWarnings": spokenWarnings, "cameraPictures": cameraPictures.rawValue]
    }

    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        recents = RecentDestinations(store: store)
        upcomingTurns = min(max(store.integer(forKey: "upcomingTurns"), 0), Self.maximumUpcomingTurns)
        categories = (store.stringArray(forKey: "categories")).map { Set($0.compactMap(PlaceCategory.init)) } ?? Set(PlaceCategory.allCases)
        liveSuggestions = store.isOn("liveSuggestions")
        voice = store.isOn("voice")
        spokenSuggestions = store.bool(forKey: "spokenSuggestions")
        roadWarnings = store.isOn("roadWarnings")
        speedCameraWarnings = store.isOn("speedCameraWarnings")
        speedSignal = store.isOn("speedSignal")
        spokenWarnings = store.isOn("spokenWarnings")
        cameraPictures = store.string(forKey: "cameraPictures").flatMap(CameraPictures.init) ?? .always
    }
}

private extension UserDefaults {
    /// On until it is turned off. Launch arguments such as `-voice NO` also work.
    func isOn(_ key: String) -> Bool { object(forKey: key) == nil || bool(forKey: key) }
}
