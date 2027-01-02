#if DEBUG
import Combine
import CoreLocation
import TravelCore

/// The trial of driving without Mapbox. Routes come from Stadia Maps, and `RouteFollower` in TravelCore does the guidance.
/// Without a destination the position of the phone is used as it is, so the car can be drawn a little beside the road.
@MainActor
final class StadiaBackend: NavigationBackend {
    /// What the map draws.
    struct ShownRoutes {
        var main: RoutePath
        var others: [RoutePath] = []
        /// The destination last.
        var stops: [Coordinate]
    }

    var onEvent: ((NavigationEvent) -> Void)?
    /// Where the car is, also when no trip is running. Keeps its course when the car stands still. On the road while a route is followed.
    let locations = CurrentValueSubject<CLLocation?, Never>(nil)
    let shownRoutes = CurrentValueSubject<ShownRoutes?, Never>(nil)
    /// Meters along the route, and to the next turn.
    private(set) var progress: (position: Double, toTurn: Double)?
    let traffic = MapTraffic()
    private let source: any RouteSource
    private let phone: PhoneLocation?
    private var road: (name: String?, at: CLLocation)?
    private var counting: Task<Void, Never>?
    /// As the phone saw it.
    private var here: CLLocation?

    private var planned: (routes: [ValhallaRoute], selected: Int, stops: [Stop])?
    private var follower: RouteFollower?
    private var route: ValhallaRoute?
    private var steps: [GuidanceStep] = []
    /// The name of the road of each step.
    private var roads: [String] = []
    /// What is left of the trip, the destination last.
    private var stops: [Stop] = []
    private var rerouting: Task<Void, Never>?
    private var isLooking = false
    private var hasArrived = false
    /// Seconds to wait between attempts to get a new route.
    private var pause: TimeInterval = 0
    /// Changes with every trip and every new route, so that late answers can be told from expected ones.
    private var generation = 0
    private var trip = 0
    private var loggedAt = Date.distantPast

    /// - Parameter phone: nil in tests, which call `receive` themselves.
    init(source: any RouteSource, phone: PhoneLocation? = PhoneLocation()) {
        self.source = source
        self.phone = phone
        DeadZone.onChange = { [traffic] in traffic.isOffline = $0 }
        if DeadZone.requested?.lowerBound == 0 { DeadZone.start() }
        phone?.onUpdate = { [weak self] in self?.receive($0) }
        phone?.start()
    }

    // MARK: The position

    func receive(_ location: CLLocation) {
        // A bad position is worse than none, unless it is the first one.
        guard location.horizontalAccuracy >= 0, here == nil || location.horizontalAccuracy <= 100 else { return }
        // The course is noise, or missing, when the car hardly moves.
        let isMoving = location.speed > 1 && location.course >= 0
        let seen = place(location, at: location.coordinate, course: isMoving ? location.course : here?.course ?? -1)
        here = seen
        let update = follower?.update(.init(coordinate: Coordinate(seen.coordinate), course: isMoving ? seen.course : nil, speed: seen.speed,
                                            accuracy: seen.horizontalAccuracy, time: seen.timestamp.timeIntervalSinceReferenceDate))
        let shown = update?.onRoad.map { place(seen, at: $0.clLocation, course: seen.course >= 0 ? seen.course : update?.roadCourse ?? -1) } ?? seen
        // The map asks for the progress when it is told the position.
        progress = update.map { ($0.position, $0.stepDistanceRemaining) }
        locations.send(shown)
        let isOnRoad = update?.onRoad != nil
        onEvent?(.vehicle(Vehicle(
            coordinate: Coordinate(shown.coordinate), course: shown.course >= 0 ? shown.course : nil, speed: shown.speed,
            speedLimit: isOnRoad ? update.flatMap { route?.path.speedLimit(at: $0.position) } : nil,
            roadName: isOnRoad ? update.flatMap { roadOfStep($0.stepIndex) } ?? roadOnMap(near: seen) : roadOnMap(near: seen),
            accuracy: shown.horizontalAccuracy)))
        if let update { report(update) }
    }

    private func place(_ l: CLLocation, at coordinate: CLLocationCoordinate2D, course: Double) -> CLLocation {
        CLLocation(coordinate: coordinate, altitude: l.altitude, horizontalAccuracy: l.horizontalAccuracy, verticalAccuracy: l.verticalAccuracy,
                   course: course, speed: max(0, l.speed), timestamp: l.timestamp)
    }

    private func roadOfStep(_ index: Int) -> String? {
        guard roads.indices.contains(index), !roads[index].isEmpty else { return nil }
        return roads[index]
    }

    /// The map does not read the road while the app is hidden, and then the name is soon that of another road.
    private func roadOnMap(near location: CLLocation) -> String? {
        road.flatMap { $0.at.distance(from: location) < 300 ? $0.name : nil }
    }

    /// Called by the map, which knows the names of the roads it draws. nil when it cannot tell which road the car is on.
    func sees(road name: String?) {
        if let here { road = (name, here) }
    }

    // MARK: Guidance

    private func report(_ update: RouteFollower.Update) {
        log(update)
        onEvent?(.guidance(Guidance(
            steps: steps, stepIndex: update.stepIndex, stepDistanceRemaining: update.stepDistanceRemaining, stepDurationRemaining: update.stepDurationRemaining,
            distanceRemaining: update.distanceRemaining, durationRemaining: update.durationRemaining, distanceTraveled: update.position)))
        if let text = update.announcement { onEvent?(.spoken(text)) }
        for _ in 0..<min(update.stopsReached, stops.count - 1) {
            stops.removeFirst()
            onEvent?(.reachedStop)
        }
        if update.hasArrived, !hasArrived {
            hasArrived = true
            onEvent?(.arrived)
        }
        if update.isOffRoute { reroute() } else if isLooking { stopLooking() }
    }

    private func follow(_ new: ValhallaRoute, to stops: [Stop]) {
        generation += 1
        rerouting?.cancel()
        rerouting = nil
        isLooking = false
        pause = 0
        hasArrived = false
        self.stops = stops
        route = new
        follower = RouteFollower(route: new)
        steps = Self.steps(of: new, to: stops)
        let all = new.legs.flatMap(\.steps)
        roads = all.map { RoadText.road(names: $0.names, codes: $0.codes) }
        var ends: [Coordinate] = [], count = 0
        for leg in new.legs {
            count += leg.steps.count
            ends.append(new.path.coordinate(at: count < all.count ? all[count].start : new.path.length))
        }
        progress = (0, steps.first?.distance ?? 0)
        shownRoutes.send(ShownRoutes(main: new.path, stops: ends))
        onEvent?(.route(new.path))
        DeadZone.start()
        // The position is used again, so that the next turn is shown at once.
        if let here { receive(here) }
    }

    static func steps(of route: ValhallaRoute, to stops: [Stop]) -> [GuidanceStep] {
        func signs(_ step: ValhallaRoute.Step) -> GuidanceStep.Signs {
            .init(names: step.names, codes: step.codes, towards: step.destinations, exit: step.roundaboutExit)
        }
        return route.legs.enumerated().flatMap { leg, content in
            content.steps.enumerated().map { index, step in
                GuidanceStep(maneuver: step.maneuver, modifier: step.modifier, signs: signs(step), next: content.steps.dropFirst(index + 1).first.map(signs),
                             destination: stops.indices.contains(leg) ? stops[leg].name : nil, distance: step.distance, duration: step.duration)
            }
        }
    }

    /// Asks for a new route until there is one or the car is back on the old.
    private func reroute() {
        guard rerouting == nil, !stops.isEmpty else { return }
        if !isLooking {
            isLooking = true
            onEvent?(.rerouting(true))
        }
        let asked = generation
        rerouting = Task { [weak self, pause] in
            if pause > 0 { try? await Task.sleep(for: .seconds(pause)) }
            guard let self, !Task.isCancelled, asked == generation else { return }
            do {
                let new = try await calculate(stops, alternatives: 0, reason: "offRoute")
                guard !Task.isCancelled, asked == generation, let best = new.first else { return }
                follow(best, to: stops)
            } catch {
                guard !Task.isCancelled, asked == generation else { return }
                // The next position starts a new attempt. When the account has reached its limit, asking often does no good.
                self.pause = (error as? ValhallaError) == .tooManyRequests ? 30 : min(5, max(1, self.pause * 2))
                rerouting = nil
            }
        }
    }

    private func stopLooking() {
        generation += 1
        rerouting?.cancel()
        rerouting = nil
        isLooking = false
        pause = 0
        onEvent?(.rerouting(false))
    }

    // MARK: Routes

    private func calculate(_ stops: [Stop], alternatives: Int, reason: String) async throws -> [ValhallaRoute] {
        guard let here else { throw NavigationFailure.noPosition }
        let asked = ContinuousClock.now
        do {
            // A moving car must not be asked to turn around.
            let routes = try await source.routes(from: Coordinate(here.coordinate), to: stops.map(\.coordinate),
                                                 course: here.course >= 0 && here.speed > 3 ? here.course : nil, alternatives: alternatives)
            TripLog.write("routeRequest", ["for": reason, "ms": TripLog.milliseconds(since: asked), "routes": routes.count])
            return routes
        } catch {
            TripLog.write("routeRequest", ["for": reason, "ms": TripLog.milliseconds(since: asked), "error": (error as? ValhallaError).map { "\($0)" } ?? TripLog.code(error)])
            throw error
        }
    }

    func planRoutes(to stops: [Stop]) async throws -> [RouteOption] {
        let routes = try await calculate(stops, alternatives: 2, reason: "plan")
        planned = (routes, 0, stops)
        showPlan()
        return routes.enumerated().map { index, route in
            RouteOption(id: index, name: RoadText.route(route.legs.map(\.roads).joined(separator: ",")), path: route.path,
                        distance: route.distance, duration: route.duration)
        }
    }

    private func showPlan() {
        guard let planned else { return shownRoutes.send(nil) }
        let others = planned.routes.enumerated().filter { $0.offset != planned.selected }.map(\.element.path)
        shownRoutes.send(ShownRoutes(main: planned.routes[planned.selected].path, others: others, stops: planned.stops.map(\.coordinate)))
    }

    func selectRoute(_ id: Int) async {
        guard planned?.routes.indices.contains(id) == true else { return }
        planned?.selected = id
        showPlan()
    }

    func clearPlan() {
        planned = nil
        if follower == nil { shownRoutes.send(nil) }
    }

    func travelTime(to stops: [Stop]) async throws -> TimeInterval {
        guard let best = try await calculate(stops, alternatives: 0, reason: "detour").first else { throw NavigationFailure.noRoute }
        return best.duration
    }

    func updateStops(_ stops: [Stop]) async throws {
        let trip = trip
        let routes = try await calculate(stops, alternatives: 0, reason: "stops")
        // The trip may have ended meanwhile. A new route after a wrong turn is no reason to forget the stop.
        guard follower != nil, trip == self.trip, let best = routes.first else { return }
        follow(best, to: stops)
    }

    // MARK: The trip

    func startGuidance() throws {
        guard let planned else { throw NavigationFailure.noRoute }
        let isNew = counting == nil
        if isNew { beginTrip() }
        self.planned = nil
        follow(planned.routes[planned.selected], to: planned.stops)
    }

    func startFreeDrive() {
        clearPlan()
        beginTrip()
        DeadZone.start()
    }

    private func beginTrip() {
        phone?.stop()
        phone?.start(driving: true)
        logTraffic()
        counting?.cancel()
        counting = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                self?.logTraffic()
            }
        }
    }

    func stop() {
        logTraffic()
        counting?.cancel()
        counting = nil
        trip += 1
        generation += 1
        rerouting?.cancel()
        rerouting = nil
        isLooking = false
        pause = 0
        follower = nil
        route = nil
        steps = []
        stops = []
        progress = nil
        clearPlan()
        phone?.stop()
        phone?.start()
    }

    // MARK: The log

    private func logTraffic() {
        let count = traffic.take(), routes = source as? StadiaRoutes
        if counting != nil { TripLog.write("mapTraffic", ["tiles": count.tiles, "other": count.other, "routes": routes?.count]) }
        routes?.count = 0
    }

    /// How well the position fits the route. Tells after a drive if the limits of `RouteFollower` are right.
    private func log(_ update: RouteFollower.Update) {
        guard Date.now.timeIntervalSince(loggedAt) >= 10 else { return }
        loggedAt = .now
        TripLog.write("match", ["offset": TripLog.rounded(update.offset, 1), "onRoad": update.onRoad != nil, "off": update.isOffRoute])
    }
}

/// Finds nothing, until the trial has a search.
struct NoSearch: DestinationSearch {
    func suggestions(for text: String, near: Coordinate?) async throws -> [SearchHit] { [] }
    func stop(for hit: SearchHit) async throws -> Stop? { nil }
    func coordinate(of address: PostalAddress) async throws -> Coordinate? { nil }
}
#endif
