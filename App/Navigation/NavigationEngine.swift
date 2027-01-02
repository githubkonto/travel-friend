import CoreLocation
import SwiftUI
import TravelCore

/// What the map shows besides the route and the car, which the engine knows itself.
struct TripMapContent {
    var places: [PlaceCandidate]
    var incidents: [RoadIncident]
    var restAreas: [RestArea]
    var chargers: [Charger]
    /// The camera follows the car. Otherwise it shows the whole route.
    var follows: Bool
    /// Room for the trip bar and the card above it, on a phone held upright. nil without a card.
    var cardSpace: CGFloat?
    var overview: AppSettings.TripOverview
    var isExploring: Bool
    var isOffRoute: Bool
}

/// The parts that come from one supplier: guidance, map and search. Chosen once, when the app starts.
@MainActor
struct NavigationEngine {
    var backend: any NavigationBackend
    /// A new one each time the search is opened, since services may bill per session.
    var makeSearch: () -> any DestinationSearch
    /// The binding is true once the user has moved the map by hand. The last argument is called when a place is tapped.
    var map: (TripMapContent, Binding<Bool>, @escaping (PlaceCandidate) -> Void) -> AnyView

    static func mapbox(simulatedFrom origin: Coordinate? = nil) -> NavigationEngine {
        let backend = MapboxBackend(simulatedFrom: origin.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) })
        return NavigationEngine(backend: backend, makeSearch: { MapboxSearch() },
                                map: { AnyView(MapboxTripMap(backend: backend, content: $0, isMoved: $1, select: $2)) })
    }

    #if DEBUG
    static func demo(pace: Double) -> NavigationEngine {
        let backend = DemoBackend(pace: pace)
        return NavigationEngine(backend: backend, makeSearch: { MapboxSearch() }, map: { _, _, _ in AnyView(DemoMap(path: backend.path)) })
    }

    /// The trial of MapLibre and Stadia Maps, see map-migration.md. Start the app with `-engine stadia`.
    /// The search does not work yet. nil without a key.
    static func stadia() -> NavigationEngine? {
        let key = Bundle.main.object(forInfoDictionaryKey: "StadiaKey") as? String ?? ""
        guard !key.isEmpty else { return nil }
        let backend = StadiaBackend(source: StadiaRoutes(key: key))
        return NavigationEngine(backend: backend, makeSearch: { NoSearch() },
                                map: { AnyView(StadiaTripMap(backend: backend, key: key, content: $0, isMoved: $1, select: $2)) })
    }
    #endif
}

extension EnvironmentValues {
    @Entry var engine: NavigationEngine?
}
