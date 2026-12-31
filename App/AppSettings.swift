import Foundation
import Observation
import TravelCore

@MainActor @Observable
final class AppSettings {
    static let maximumUpcomingTurns = 5

    /// How many coming turns to list with time. 0 turns the list off.
    var upcomingTurns: Int { didSet { store.set(upcomingTurns, forKey: "upcomingTurns") } }
    var categories: Set<PlaceCategory> { didSet { store.set(categories.map(\.rawValue).sorted(), forKey: "categories") } }
    /// Pizzerias, grills, sushi and the like among the food places.
    var fastFood: Bool { didSet { store.set(fastFood, forKey: "fastFood") } }
    var liveSuggestions: Bool { didSet { store.set(liveSuggestions, forKey: "liveSuggestions") } }
    var voice: Bool { didSet { store.set(voice, forKey: "voice") } }
    var spokenSuggestions: Bool { didSet { store.set(spokenSuggestions, forKey: "spokenSuggestions") } }

    var roadWarnings: Bool { didSet { store.set(roadWarnings, forKey: "roadWarnings") } }
    var speedCameraWarnings: Bool { didSet { store.set(speedCameraWarnings, forKey: "speedCameraWarnings") } }
    /// A short sound when driving too fast towards a speed camera, also with the voice off.
    var speedSignal: Bool { didSet { store.set(speedSignal, forKey: "speedSignal") } }
    var spokenWarnings: Bool { didSet { store.set(spokenWarnings, forKey: "spokenWarnings") } }
    var cameraPictures: CameraPictures { didSet { store.set(cameraPictures.rawValue, forKey: "cameraPictures") } }

    /// A sign when the car enters another municipality or county.
    var showsBorders: Bool { didSet { store.set(showsBorders, forKey: "showsBorders") } }
    /// Suggests a rest area after a long time without a pause.
    var suggestsPause: Bool { didSet { store.set(suggestsPause, forKey: "suggestsPause") } }
    /// Shows fast chargers.
    var electricCar: Bool { didSet { store.set(electricCar, forKey: "electricCar") } }
    /// Tells about serious things on the road while another app is on screen.
    var notifications: Bool { didSet { store.set(notifications, forKey: "notifications") } }

    /// How much of the trip to show while driving. Changed by tapping the trip bar.
    var tripOverview: TripOverview { didSet { store.set(tripOverview.rawValue, forKey: "tripOverview") } }

    /// Only the figures, a thin line below them, or an upright bar with what lies ahead.
    enum TripOverview: String, CaseIterable {
        case figures, line, bar
        var next: TripOverview { self == .figures ? .line : self == .line ? .bar : .figures }
    }

    /// When to show pictures from road cameras: at every camera, or only where the road may be difficult.
    enum CameraPictures: String { case always, whenNeeded }

    let recents: RecentDestinations

    /// For the trip log.
    var logged: [String: Any?] {
        ["upcomingTurns": upcomingTurns, "categories": categories.map(\.rawValue).sorted(), "fastFood": fastFood, "liveSuggestions": liveSuggestions, "voice": voice,
         "spokenSuggestions": spokenSuggestions, "roadWarnings": roadWarnings, "speedCameraWarnings": speedCameraWarnings,
         "speedSignal": speedSignal, "spokenWarnings": spokenWarnings, "cameraPictures": cameraPictures.rawValue,
         "tripOverview": tripOverview.rawValue, "showsBorders": showsBorders, "suggestsPause": suggestsPause, "electricCar": electricCar, "notifications": notifications]
    }

    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        recents = RecentDestinations(store: store)
        upcomingTurns = min(max(store.integer(forKey: "upcomingTurns"), 0), Self.maximumUpcomingTurns)
        categories = (store.stringArray(forKey: "categories")).map { Set($0.compactMap(PlaceCategory.init)) } ?? Set(PlaceCategory.allCases)
        fastFood = store.bool(forKey: "fastFood")
        liveSuggestions = store.isOn("liveSuggestions")
        voice = store.isOn("voice")
        spokenSuggestions = store.bool(forKey: "spokenSuggestions")
        roadWarnings = store.isOn("roadWarnings")
        speedCameraWarnings = store.isOn("speedCameraWarnings")
        speedSignal = store.isOn("speedSignal")
        spokenWarnings = store.isOn("spokenWarnings")
        showsBorders = store.isOn("showsBorders")
        suggestsPause = store.isOn("suggestsPause")
        electricCar = store.bool(forKey: "electricCar")
        notifications = store.bool(forKey: "notifications")
        cameraPictures = store.string(forKey: "cameraPictures").flatMap(CameraPictures.init) ?? .always
        tripOverview = store.string(forKey: "tripOverview").flatMap(TripOverview.init) ?? .figures
    }
}

private extension UserDefaults {
    /// On until it is turned off. Launch arguments such as `-voice NO` also work.
    func isOn(_ key: String) -> Bool { object(forKey: key) == nil || bool(forKey: key) }
}
