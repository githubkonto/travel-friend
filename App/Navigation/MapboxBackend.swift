import Combine
import CoreLocation
import MapboxDirections
#if DEBUG
import MapboxMaps
#endif
import MapboxNavigationCore
import TravelCore

/// The only code that talks to Mapbox navigation.
@MainActor
final class MapboxBackend: NavigationBackend {
    var onEvent: ((NavigationEvent) -> Void)?

    let provider: MapboxNavigationProvider
    let plannedRoutes = CurrentValueSubject<NavigationRoutes?, Never>(nil)
    /// Where the car is, also when no trip is running.
    let locations = CurrentValueSubject<CLLocation?, Never>(nil)
    private let phone = PhoneLocation()
    private let isSimulated: Bool
    private var allRoutes: NavigationRoutes?
    private var subscriptions: Set<AnyCancellable> = []
    /// Progress on the route being followed, for the map.
    let progress = CurrentValueSubject<RouteProgress?, Never>(nil)
    private var keeper = RouteKeeper<RouteId>()
    /// Progress on a route that has not been announced yet.
    private var early: RouteProgress?
    /// For the trip log: the engine has put back the old route.
    private var sawOldRoute = false
    private var steps: [GuidanceStep] = []
    private var legStart: [Int] = []

    static var hasToken: Bool {
        let token = Bundle.main.object(forInfoDictionaryKey: "MBXAccessToken") as? String ?? ""
        return token.hasPrefix("pk.") && !token.contains("replace-me")
    }

    init(simulatedFrom origin: CLLocation? = nil) {
        isSimulated = origin != nil
        provider = MapboxNavigationProvider(coreConfig: CoreConfig(
            locationSource: origin.map { .simulation(initialLocation: $0) } ?? .live,
            locale: Locale(identifier: "sv_SE"),
            disableBackgroundTrackingLocation: false,
            ttsConfig: .localOnly
        ))
        subscribe()
        #if DEBUG
        if DeadZone.requested?.lowerBound == 0 { DeadZone.start() }
        #endif
        if let origin {
            locations.send(origin)
        } else {
            phone.onUpdate = { [weak self] in self?.reportIdle($0) }
            phone.start()
        }
    }

    private var navigation: NavigationController { provider.navigation() }

    private func subscribe() {
        navigation.locationMatching.receive(on: DispatchQueue.main).sink { [weak self] state in
            MainActor.assumeIsolated { self?.report(state) }
        }.store(in: &subscriptions)
        navigation.routeProgress.receive(on: DispatchQueue.main).sink { [weak self] state in
            MainActor.assumeIsolated { self?.report(state?.routeProgress) }
        }.store(in: &subscriptions)
        provider.tripSession().navigationRoutes.receive(on: DispatchQueue.main).sink { [weak self] routes in
            MainActor.assumeIsolated { if let route = routes?.mainRoute { self?.follow(route) } }
        }.store(in: &subscriptions)
        navigation.voiceInstructions.receive(on: DispatchQueue.main).sink { [weak self] state in
            MainActor.assumeIsolated { self?.onEvent?(.spoken(RoadText.spoken(state.spokenInstruction.text))) }
        }.store(in: &subscriptions)
        navigation.rerouting.receive(on: DispatchQueue.main).sink { [weak self] status in
            MainActor.assumeIsolated {
                #if DEBUG
                print("rerouting", Date.now.formatted(date: .omitted, time: .standard), String("\(status.event)".prefix(120)))
                #endif
                self?.onEvent?(.rerouting(status.event is ReroutingStatus.Events.FetchingRoute))
            }
        }.store(in: &subscriptions)
        navigation.waypointsArrival.receive(on: DispatchQueue.main).sink { [weak self] status in
            MainActor.assumeIsolated {
                if status.event is WaypointArrivalStatus.Events.ToFinalDestination { self?.onEvent?(.arrived) }
                if status.event is WaypointArrivalStatus.Events.ToWaypoint { self?.onEvent?(.reachedStop) }
            }
        }.store(in: &subscriptions)
    }

    private func report(_ state: MapMatchingState) {
        let location = state.enhancedLocation
        locations.send(location)
        onEvent?(.vehicle(Vehicle(
            coordinate: Coordinate(location.coordinate),
            course: location.course >= 0 ? location.course : nil,
            speed: max(0, location.speed),
            speedLimit: state.speedLimit.value.map { Int($0.converted(to: .kilometersPerHour).value.rounded()) },
            roadName: state.roadName?.text,
            accuracy: location.horizontalAccuracy >= 0 ? location.horizontalAccuracy : nil)))
    }

    private func follow(_ new: NavigationRoute) {
        guard keeper.follow(new.routeId) else { return }
        steps = []
        legStart = []
        for leg in new.route.legs {
            legStart.append(steps.count)
            steps += leg.steps.indices.map { index in
                Self.guidanceStep(leg.steps[index], next: leg.steps.dropFirst(index + 1).first, destination: leg.destination?.name)
            }
        }
        if let path = Self.path(new.route) { onEvent?(.route(path)) }
        #if DEBUG
        print("dead zone: new route", Date.now.formatted(date: .omitted, time: .standard))
        DeadZone.start()
        #endif
        if let early, early.routeId == new.routeId { report(early) }
        early = nil
    }

    private func report(_ progress: RouteProgress?) {
        guard let progress else { return self.progress.send(nil) }
        switch keeper.progress(on: progress.routeId, now: ProcessInfo.processInfo.systemUptime) {
        case .current:
            sawOldRoute = false
            self.progress.send(progress)
        case .onlyDistances:
            if !sawOldRoute { TripLog.write("oldRoute") }
            sawOldRoute = true
        case .other: early = progress; return
        }
        let leg = progress.currentLegProgress
        guard legStart.indices.contains(progress.legIndex), steps.indices.contains(legStart[progress.legIndex] + leg.stepIndex) else { return }
        onEvent?(.guidance(Guidance(
            steps: steps, stepIndex: legStart[progress.legIndex] + leg.stepIndex,
            stepDistanceRemaining: leg.currentStepProgress.distanceRemaining,
            stepDurationRemaining: leg.currentStepProgress.durationRemaining,
            distanceRemaining: progress.distanceRemaining, durationRemaining: progress.durationRemaining,
            distanceTraveled: progress.distanceTraveled)))
    }

    /// The phone's own location is used between trips, since Mapbox bills every started free drive.
    private func reportIdle(_ location: CLLocation) {
        locations.send(location)
        onEvent?(.vehicle(Vehicle(coordinate: Coordinate(location.coordinate), course: location.course >= 0 ? location.course : nil,
                                  speed: max(0, location.speed))))
    }

    // MARK: Planning

    func planRoutes(to stops: [Stop]) async throws -> [RouteOption] {
        let routes = try await calculate(stops, alternatives: true)
        allRoutes = routes
        plannedRoutes.send(routes)
        return ([routes.mainRoute.route] + routes.alternativeRoutes.map(\.route)).enumerated().compactMap { index, route in
            Self.path(route).map {
                RouteOption(id: index, name: RoadText.route(route.legs.map(\.name).joined(separator: ",")),
                            path: $0, distance: route.distance, duration: route.expectedTravelTime)
            }
        }
    }

    func selectRoute(_ id: Int) async {
        guard let allRoutes else { return }
        plannedRoutes.send(id == 0 ? allRoutes : await allRoutes.selectingAlternativeRoute(at: id - 1) ?? allRoutes)
    }

    func clearPlan() {
        allRoutes = nil
        plannedRoutes.send(nil)
    }

    func travelTime(to stops: [Stop]) async throws -> TimeInterval {
        try await calculate(stops, alternatives: false).mainRoute.route.expectedTravelTime
    }

    private func calculate(_ stops: [Stop], alternatives: Bool) async throws -> NavigationRoutes {
        guard let location = locations.value else {
            throw NavigationFailure.noPosition
        }
        var origin = Waypoint(coordinate: location.coordinate)
        if location.course >= 0, location.speed > 3 {  // do not ask a moving car to turn around
            origin.heading = location.course
            origin.headingAccuracy = 60
        }
        let options = NavigationRouteOptions(
            waypoints: [origin] + stops.map { Waypoint(coordinate: $0.coordinate.clLocation, name: $0.publicName) },
            locale: Locale(identifier: "sv"), distanceUnit: .kilometer)
        options.includesAlternativeRoutes = alternatives && stops.count == 1
        return try await Self.answer(from: provider.routingProvider().calculateRoutes(options: options), within: .seconds(30))
    }

    /// Mapbox has no time limit of its own and keeps waiting even when its task is cancelled. Without a connection it falls
    /// back to calculating on the phone, so the limit has to leave time for that.
    private static func answer(from request: Task<NavigationRoutes, any Error>, within limit: Duration) async throws -> NavigationRoutes {
        try await withCheckedThrowingContinuation { continuation in
            var waiting: CheckedContinuation<NavigationRoutes, any Error>? = continuation
            func finish(_ result: Result<NavigationRoutes, any Error>) {
                waiting?.resume(with: result)
                waiting = nil
            }
            let timer = Task {
                try await Task.sleep(for: limit)
                request.cancel()
                finish(.failure(NavigationFailure.noRoute))
            }
            Task {
                finish(await request.result)
                timer.cancel()
            }
        }
    }

    // MARK: Driving

    func startGuidance() throws {
        guard let routes = plannedRoutes.value else { throw NavigationFailure.noRoute }
        phone.stop()
        provider.tripSession().startActiveGuidance(with: routes, startLegIndex: 0)
    }

    func startFreeDrive() {
        clearPlan()
        phone.stop()
        provider.tripSession().startFreeDrive()
    }

    func updateStops(_ stops: [Stop]) async throws {
        let routes = try await calculate(stops, alternatives: false)
        provider.tripSession().startActiveGuidance(with: routes, startLegIndex: 0)
    }

    func stop() {
        keeper.reset()
        early = nil
        clearPlan()
        provider.tripSession().setToIdle()
        if !isSimulated { phone.start() }
    }

    // MARK: Conversion

    private static func path(_ route: Route) -> RoutePath? {
        guard let shape = route.shape else { return nil }
        let limits = route.legs.flatMap { leg in leg.segmentMaximumSpeedLimits ?? [] }.map { limit -> Int? in
            // Unknown is negative, and no limit at all is infinite.
            guard let value = limit?.converted(to: .kilometersPerHour).value, value > 0, value.isFinite else { return nil }
            return Int(value.rounded())
        }
        var path = RoutePath(coordinates: shape.coordinates.map(Coordinate.init), duration: route.expectedTravelTime, speedLimits: limits)
        let length = path?.length ?? 0
        path?.ferries = ferries(route, length: length)
        return path
    }

    /// Where the route is on a ferry. The steps are measured a little differently from the line, so they are fitted to its length.
    private static func ferries(_ route: Route, length: Double) -> [ClosedRange<Double>] {
        var result: [ClosedRange<Double>] = [], position = 0.0
        let scale = route.distance > 0 ? length / route.distance : 1
        for step in route.legs.flatMap(\.steps) {
            let end = position + step.distance * scale
            if step.transportType == .ferry, end > position {
                if let last = result.last, position - last.upperBound < 50 { result[result.count - 1] = last.lowerBound...end } else { result.append(position...end) }
            }
            position = end
        }
        return result
    }

    private static func guidanceStep(_ step: RouteStep, next: RouteStep?, destination: String?) -> GuidanceStep {
        var road = RoadText.road(names: step.names ?? [], codes: step.codes ?? [])
        // Inside a roundabout there is no name; the road that matters is the one it leads to.
        if [.takeRoundabout, .takeRotary].contains(step.maneuverType), let next {
            road = RoadText.road(names: next.names ?? [], codes: next.codes ?? [])
        }
        let towards = (step.destinations ?? []).lazy.map(RoadText.clean).first { !$0.isEmpty }
        if step.maneuverType == .arrive {
            road = destination ?? ""
        } else if let towards, step.maneuverType == .takeOffRamp || road.isEmpty {
            road = road.isEmpty ? String(localized: "Mot \(towards)") : String(localized: "\(road) mot \(towards)")
        }
        if let exit = step.exitIndex {
            road = road.isEmpty ? String(localized: "Avfart \(exit)") : String(localized: "Avfart \(exit) · \(road)")
        }
        return GuidanceStep(maneuver: step.maneuverType.rawValue, modifier: step.maneuverDirection?.rawValue, road: road,
                            distance: step.distance, duration: step.expectedTravelTime)
    }
}

#if DEBUG
/// `-deadZone 10,60` takes away the connection from 10 to 60 seconds after the trip starts. From 0 it starts with the app.
@MainActor
enum DeadZone {
    private(set) static var isActive = false
    private static var hasStarted = false

    static var requested: ClosedRange<Double>? {
        let parts = (UserDefaults.standard.string(forKey: "deadZone") ?? "").split(separator: ",").compactMap { Double($0) }
        return parts.count == 2 && parts[0] <= parts[1] ? parts[0]...parts[1] : nil
    }

    static func start() {
        guard let requested, !hasStarted else { return }
        hasStarted = true
        if requested.lowerBound == 0 { set(true) }
        Task {
            try? await Task.sleep(for: .seconds(requested.lowerBound))
            set(true)
            try? await Task.sleep(for: .seconds(requested.upperBound - requested.lowerBound))
            set(false)
        }
    }

    private static func set(_ active: Bool) {
        isActive = active
        OfflineSwitch.shared.isMapboxStackConnected = !active
        print("dead zone:", active ? "offline" : "online", Date.now.formatted(date: .omitted, time: .standard))
    }
}
#endif

@MainActor
private final class PhoneLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    var onUpdate: ((CLLocation) -> Void)?
    private let manager = CLLocationManager()

    func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 10
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }

    func stop() { manager.stopUpdatingLocation() }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let last = locations.last { onUpdate?(last) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

extension Coordinate {
    init(_ c: CLLocationCoordinate2D) { self.init(latitude: c.latitude, longitude: c.longitude) }
    var clLocation: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
