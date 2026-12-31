#if DEBUG
import Foundation
import TravelCore

/// A scripted drive past Omberg, for trying every screen without Mapbox. Start the app with `-demo`.
/// The road is approximate and the times are made up.
@MainActor
final class DemoBackend: NavigationBackend {
    var onEvent: ((NavigationEvent) -> Void)?
    private(set) var path: RoutePath
    private var steps: [GuidanceStep] = []
    private var traveled = 0.0
    private var timer: Task<Void, Never>?
    /// `-demoSpeed 95` drives faster than the limit of 80.
    private let speed = (UserDefaults.standard.object(forKey: "demoSpeed") == nil ? 80 : max(1, UserDefaults.standard.double(forKey: "demoSpeed"))) / 3.6
    /// How many simulated seconds pass per real second.
    private let pace: Double

    init(pace: Double) {
        self.pace = pace
        let points = [(58.235, 14.655), (58.262, 14.668), (58.290, 14.672), (58.318, 14.690), (58.345, 14.715), (58.372, 14.752),
                      (58.398, 14.790), (58.420, 14.835), (58.446, 14.888), (58.470, 14.935), (58.505, 14.985), (58.538, 15.036)]
        path = RoutePath(coordinates: points.map { Coordinate(latitude: $0.0, longitude: $0.1) }, duration: 1)!
        path = RoutePath(coordinates: path.coordinates, duration: path.length / speed)!
        // `-ferry YES` puts a made-up ferry on the road near Motala.
        if UserDefaults.standard.bool(forKey: "ferry") {
            let start = path.project(Coordinate(latitude: 58.480, longitude: 14.949)).distanceAlong
            path.ferries = [start...(start + 1_800)]
        }
        let turns: [(String, String?, String, Double)] = [
            ("depart", nil, "Väg 50", 0.36), ("turn", "right", "Riksväg 50", 0.16), ("roundabout", "straight", "Avfart 2 · Vadstenavägen", 0.18),
            ("turn", "left", "Slottsgatan", 0.17), ("turn", "slight right", "Motalavägen", 0.13)]
        steps = turns.map { GuidanceStep(maneuver: $0.0, modifier: $0.1, road: $0.2, distance: path.length * $0.3, duration: path.duration * $0.3) }
        steps.append(GuidanceStep(maneuver: "arrive", road: "Motala", distance: 0, duration: 0))
    }

    func planRoutes(to stops: [Stop]) async throws -> [RouteOption] {
        [RouteOption(id: 0, name: "Väg 50", path: path, distance: path.length, duration: path.duration + Double(stops.count - 1) * 300)]
    }
    func selectRoute(_ id: Int) async {}
    func clearPlan() {}
    func travelTime(to stops: [Stop]) async throws -> TimeInterval {
        // A place is a bit off the road, a rest area beside it.
        (path.length - traveled) / speed + stops.dropLast().reduce(0) { $0 + ($1.placeID == nil ? 90 : 340) }
    }
    /// The road stays the same, also with a stop.
    func updateStops(_ stops: [Stop]) async throws {}

    func startGuidance() throws {
        onEvent?(.route(path))
        run(guided: true)
    }
    func startFreeDrive() { run(guided: false) }
    func stop() {
        timer?.cancel()
        traveled = 0
    }

    private func run(guided: Bool) {
        timer?.cancel()
        traveled = 0
        timer = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.step(guided: guided) else { return }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func step(guided: Bool) -> Bool {
        traveled = min(path.length, traveled + speed * pace / 4)
        let here = path.coordinate(at: traveled), ahead = path.coordinate(at: traveled + 50)
        onEvent?(.vehicle(Vehicle(coordinate: here, course: here.bearing(to: ahead), speed: speed, speedLimit: 80, roadName: "Väg 50")))
        guard guided else { return traveled < path.length }
        var index = 0, end = steps[0].distance
        while traveled >= end, index < steps.count - 2 { index += 1; end += steps[index].distance }
        let left = max(0, end - traveled)
        onEvent?(.guidance(Guidance(steps: steps, stepIndex: index, stepDistanceRemaining: left, stepDurationRemaining: left / speed,
                                    distanceRemaining: path.length - traveled, durationRemaining: (path.length - traveled) / speed,
                                    distanceTraveled: traveled)))
        if traveled >= path.length { onEvent?(.arrived); return false }
        return true
    }
}
#endif
