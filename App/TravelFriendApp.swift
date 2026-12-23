import SwiftUI
import TravelCore

@main
struct TravelFriendApp: App {
    @State private var trip: TripModel?

    init() {
        // The database is part of the app, so it is always there unless the build is broken.
        let database = Bundle.main.url(forResource: "places", withExtension: "sqlite")
        let settings = AppSettings()
        var backend: (any NavigationBackend)?
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-demo") {
            backend = DemoBackend(pace: max(1, UserDefaults.standard.double(forKey: "pace")))
        } else if MapboxBackend.hasToken {
            backend = MapboxBackend(simulated: arguments.contains("-simulate"))
        }
        #else
        if MapboxBackend.hasToken { backend = MapboxBackend(simulated: false) }
        #endif
        _trip = State(initialValue: backend.map { TripModel(backend: $0, settings: settings, database: database) })
    }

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
