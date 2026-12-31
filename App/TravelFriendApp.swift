import CoreLocation
import SwiftUI
import TravelCore

@main
struct TravelFriendApp: App {
    @State private var trip: TripModel?
    #if DEBUG
    private let reports = SystemReports(folder: TripLog.folder)
    #endif

    init() {
        // The database is part of the app, so it is always there unless the build is broken.
        let database = Bundle.main.url(forResource: "places", withExtension: "sqlite")
        let settings = AppSettings()
        var backend: (any NavigationBackend)?
        var roadSource: (any RoadSource)? = RoadDownloader()
        #if DEBUG
        TripLog.shared = TripLog()
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-demo") {
            backend = DemoBackend(pace: max(1, UserDefaults.standard.double(forKey: "pace")))
            roadSource = DemoRoadSource()
        } else if MapboxBackend.hasToken {
            backend = MapboxBackend(simulatedFrom: Self.launchCoordinate("simulateFrom").map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) })
        }
        #else
        if MapboxBackend.hasToken { backend = MapboxBackend() }
        #endif
        let road = RoadModel(source: roadSource, roadside: Bundle.main.url(forResource: "roadside", withExtension: "json"))
        var config = SuggestionConfig()
        #if DEBUG
        // `-pauseAfter 60` suggests a pause after that many seconds.
        let pauseAfter = UserDefaults.standard.double(forKey: "pauseAfter")
        if pauseAfter > 0 { config.pauseAfter = pauseAfter; config.pauseMinimumTimeLeft = 0 }
        #endif
        let trip = backend.map { [config] in TripModel(backend: $0, settings: settings, database: database, road: road, config: config) }
        _trip = State(initialValue: trip)
        #if DEBUG
        // `-clock 12:30` tells which places are open at that time today.
        let parts = (UserDefaults.standard.string(forKey: "clock") ?? "").split(separator: ":").compactMap { Int($0) }
        if parts.count == 2, let set = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: .now) {
            let offset = set.timeIntervalSinceNow
            trip?.clock = { .now.addingTimeInterval(offset) }
        }
        #endif
    }

    #if DEBUG
    /// Reads a launch argument such as `-simulateFrom 59.33,18.06`.
    static func launchCoordinate(_ name: String) -> Coordinate? {
        let parts = (UserDefaults.standard.string(forKey: name) ?? "").split(separator: ",").compactMap { Double($0) }
        return parts.count == 2 ? Coordinate(latitude: parts[0], longitude: parts[1]) : nil
    }
    #endif

    var body: some Scene {
        WindowGroup {
            if let trip {
                RootView().environment(trip)
            } else {
                ContentUnavailableView("Kartnyckel saknas", systemImage: "key.slash",
                                       description: Text("Lägg in en publik Mapbox-nyckel i Config/Secrets.xcconfig och bygg om appen."))
            }
        }
    }
}
