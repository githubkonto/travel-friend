import Foundation
import TravelCore

struct Vehicle: Equatable, Sendable {
    var coordinate: Coordinate
    var course: Double?
    /// Meters per second.
    var speed: Double
    var speedLimit: Int?
    var roadName: String?
    /// Meters the position may be wrong.
    var accuracy: Double?
}

struct Guidance: Equatable, Sendable {
    /// All steps of the route, across stops.
    var steps: [GuidanceStep]
    var stepIndex: Int
    var stepDistanceRemaining: Double
    var stepDurationRemaining: TimeInterval
    var distanceRemaining: Double
    var durationRemaining: TimeInterval
    var distanceTraveled: Double

    func upcoming(_ count: Int) -> [UpcomingManeuver] {
        upcomingManeuvers(steps: steps, currentIndex: stepIndex, distanceRemaining: stepDistanceRemaining,
                          durationRemaining: stepDurationRemaining, count: count)
    }
}

struct Stop: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    var name: String
    /// The address, when it is known.
    var detail = ""
    var coordinate: Coordinate
    var placeID: Int64?
    /// The name is that of a contact, and must not leave the phone.
    var isContact = false

    /// The name that may be sent to a navigation service.
    var publicName: String { isContact ? detail : name }
}

extension Stop {
    init(_ candidate: PlaceCandidate) {
        self.init(name: candidate.place.name, coordinate: candidate.place.coordinate, placeID: candidate.id)
    }

    init(_ area: RestArea) { self.init(name: String(localized: "Rastplats \(area.name)"), coordinate: area.coordinate) }

    func isSamePlace(as other: Stop) -> Bool { placeID == other.placeID && (placeID != nil || coordinate == other.coordinate) }
}

struct RouteOption: Identifiable, Sendable {
    var id: Int
    var name: String
    var path: RoutePath
    var distance: Double
    var duration: TimeInterval
}

enum NavigationEvent {
    case vehicle(Vehicle)
    case guidance(Guidance)
    /// A new route line, at the start, after rerouting or when stops change.
    case route(RoutePath)
    /// The car has left the route and a new one is being looked for (true), or that attempt has ended (false).
    /// Attempts repeat until one gives a new `route`, either as one long search or as a new one about every second.
    case rerouting(Bool)
    case spoken(String)
    case reachedStop
    case arrived
}

enum NavigationFailure: Error {
    case noPosition, noRoute
}

/// Everything the app needs from a navigation engine.
@MainActor
protocol NavigationBackend: AnyObject {
    var onEvent: ((NavigationEvent) -> Void)? { get set }
    /// Calculates routes from the current position and shows them on the map.
    func planRoutes(to stops: [Stop]) async throws -> [RouteOption]
    func selectRoute(_ id: Int) async
    func clearPlan()
    func startGuidance() throws
    func startFreeDrive()
    func stop()
    /// Changes the stops of the ongoing trip.
    func updateStops(_ stops: [Stop]) async throws
    /// Total travel time from here through the stops, without changing anything.
    func travelTime(to stops: [Stop]) async throws -> TimeInterval
}
