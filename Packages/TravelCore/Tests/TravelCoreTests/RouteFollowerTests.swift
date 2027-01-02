import Foundation
import Testing
@testable import TravelCore

/// The routes in the folder `Answers`, and those in the folder that ROUTE_ANSWERS names, if any.
private let routes: [String] = {
    let inside = Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: "Answers") ?? []
    let outside = ProcessInfo.processInfo.environment["ROUTE_ANSWERS"].flatMap {
        try? FileManager.default.contentsOfDirectory(at: URL(filePath: $0), includingPropertiesForKeys: nil)
    } ?? []
    return (inside + outside.filter { $0.pathExtension == "json" }).map(\.path).sorted()
}()

@Suite struct RouteFollowerTests {
    private func route(_ path: String) throws -> ValhallaRoute {
        try #require(try ValhallaRoute.routes(from: Data(contentsOf: URL(filePath: path))).first)
    }

    private func named(_ name: String) throws -> ValhallaRoute { try route(try #require(routes.first { $0.hasSuffix("/\(name).json") })) }

    /// A route on an open field: meters to the east and north, a step between each pair of points.
    private func field(_ points: [(Double, Double)], stepsAt: Set<Int> = []) throws -> ValhallaRoute {
        let origin = Coordinate(latitude: 58, longitude: 15)
        let path = try #require(RoutePath(coordinates: points.map { moved(origin, east: $0.0, north: $0.1) }, duration: 600,
                                          speedLimits: Array(repeating: 50, count: points.count - 1)))
        let starts = [0] + stepsAt.sorted()
        let steps = starts.enumerated().map { n, i in
            let end = n + 1 < starts.count ? starts[n + 1] : points.count - 1
            return ValhallaRoute.Step(maneuver: n == 0 ? "depart" : "turn", names: [], codes: [], destinations: [], isFerry: false,
                                      distance: path.cumulative[end] - path.cumulative[i], duration: 60,
                                      announcements: [.init(distance: 200, text: "Om 200 meter \(n)"), .init(distance: 50, text: "Nu \(n)")], start: path.cumulative[i])
        }
        return ValhallaRoute(path: path, distance: path.length, duration: 600, legs: [.init(roads: "", steps: steps)])
    }

    /// Whole drives with errors in the position: never off the route, in the right place, every turn announced in time.
    @Test(arguments: routes, [UInt64(1), 2, 3, 4, 5, 6])
    func drivesTheWholeRoute(file: String, seed: UInt64) throws {
        let route = try route(file), steps = route.legs.flatMap(\.steps)
        var follower = RouteFollower(route: route), simulator = DriveSimulator(seed: seed)
        var said: [(along: Double, text: String)] = [], stops = 0, worst = 0.0, offRoute: [Double] = [], lastPosition = 0.0, back = 0.0, wrongStep = 0, count = 0
        var arrived = false
        simulator.drive(route.path) { along, fix in
            let update = follower.update(fix)
            count += 1
            let isFerry = route.path.ferries.contains { $0.contains(along) }
            if !isFerry { worst = max(worst, abs(update.position - along)) }
            if update.isOffRoute { offRoute.append(along) }
            if let text = update.announcement { said.append((along, text)) }
            stops += update.stopsReached
            back = max(back, lastPosition - update.position)
            lastPosition = update.position
            let step = steps.lastIndex { $0.start <= along && $0.distance > 0 } ?? 0
            if step != update.stepIndex, abs(steps[max(step, update.stepIndex)].start - along) > 40 { wrongStep += 1 }
            arrived = arrived || update.hasArrived
            return true
        }
        let name = URL(filePath: file).lastPathComponent
        #expect(offRoute.isEmpty, "\(name): off the route at \(offRoute.prefix(5))")
        #expect(worst < 60, "\(name)")
        #expect(back < 60, "\(name)")
        #expect(wrongStep == 0, "\(name)")
        #expect(stops == route.legs.count - 1, "\(name)")
        #expect(arrived, "\(name)")
        // Before each turn that has something to say, something is said, and not after it. Steps of a few meters are part of what was said before.
        for step in steps where !step.announcements.isEmpty && step.distance > 30 {
            let end = step.start + step.distance
            let heard = said.filter { entry in step.announcements.contains { $0.text == entry.text } && entry.along >= step.start - 40 && entry.along <= end + 25 }
            #expect(!heard.isEmpty, "\(name): nothing said before \(Int(end)) of \(step.announcements.map(\.text))")
        }
        if ProcessInfo.processInfo.environment["ROUTE_ANSWERS"] != nil, seed == 1 {
            print("drive: \(name) \(Int(route.path.length / 1000)) km, \(count) s, \(said.count) said, at most \(Int(worst)) m wrong along the road")
        }
    }

    /// At every turn of every route the car goes straight on instead.
    @Test(arguments: routes) func noticesWrongTurns(file: String) throws {
        let route = try route(file), steps = route.legs.flatMap(\.steps), path = route.path
        var delays: [Int] = [], missed: [Int] = []
        let turns = steps.dropFirst().filter { $0.start > 200 && $0.start < path.length - 250 && !$0.isFerry }.map(\.start)
            // At the quay nobody can tell the queue from a wrong turn.
            .filter { start in !path.ferries.contains { start > $0.lowerBound - 60 && start < $0.upperBound } }
        var follower = RouteFollower(route: route), simulator = DriveSimulator(seed: 7), left = turns[...]
        simulator.drive(path) { along, fix in
            while let turn = left.first, along >= turn - 12 {
                left.removeFirst()
                let course = path.coordinate(at: turn - 20).bearing(to: path.coordinate(at: turn - 1))
                let after = path.coordinate(at: turn + 2).bearing(to: path.coordinate(at: turn + 40))
                // Where the road hardly bends, straight on is the right way.
                guard bearingDifference(course, after) > 40 else { continue }
                // And where the road soon bends back, straight on is nearly the same way.
                let straight = [120.0, 200].map { moved(path.coordinate(at: turn), east: sin(course * .pi / 180) * $0, north: cos(course * .pi / 180) * $0) }
                guard straight.allSatisfy({ path.project($0).offset > 40 }) else { continue }
                // Copies, so that the drive itself goes on along the route.
                var lost = follower, other = DriveSimulator(seed: UInt64(turn), startingAt: fix.time), seconds = 0, noticed = false
                other.goStraight(from: path.coordinate(at: along), course: course, speed: 11, seconds: 20) { _, fix in
                    seconds += 1
                    noticed = lost.update(fix).isOffRoute
                    return !noticed
                }
                if noticed { delays.append(seconds) } else { missed.append(Int(turn)) }
            }
            _ = follower.update(fix)
            return true
        }
        let name = URL(filePath: file).lastPathComponent
        if ProcessInfo.processInfo.environment["ROUTE_ANSWERS"] != nil {
            print("wrong turns: \(name) \(delays.sorted()) missed \(missed)")
        }
        #expect(missed.isEmpty, "\(name): \(missed)")
        #expect(delays.allSatisfy { $0 <= 8 }, "\(name): \(delays.sorted())")
    }

    /// In to the abbey ruin and out the same way, with the car parked for a while.
    @Test(arguments: [0.0, 60, 120]) func turnsBackAtAStop(before: Double) throws {
        let route = try named("vadstena-alvastra-odeshog"), steps = route.legs.flatMap(\.steps)
        let stop = route.legs[1].steps[0].start
        var follower = RouteFollower(route: route), simulator = DriveSimulator(seed: 4), stops: [Double] = [], offRoute = 0, texts: [String] = []
        func check(_ along: Double, _ fix: RouteFollower.Fix) -> Bool {
            let update = follower.update(fix)
            if update.stopsReached > 0 { stops.append(along) }
            if update.isOffRoute { offRoute += 1 }
            if along > stop, let text = update.announcement { texts.append(text) }
            if along > stop + before + 60 {
                #expect(abs(update.position - along) < 40)
                #expect(update.stepIndex >= route.legs[0].steps.count)
            }
            return along < stop + 4_000
        }
        // Some park before the very end and turn there.
        simulator.drive(route.path, to: stop - before, standingAt: [stop - before - 1: 120], check)
        simulator.drive(route.path, from: stop + before, check)
        #expect(stops.count == 1)
        #expect(offRoute == 0)
        #expect(texts.contains { $0.hasPrefix("Sväng vänster in på") || $0.hasPrefix("Sväng vänster") }, "\(texts)")
        #expect(steps.count == 17)
    }

    /// Turning back far from the stop: the stop is not reached, so the app must lead the driver back to it.
    @Test func turningBackTooEarlyIsOffTheRoute() throws {
        let route = try named("vadstena-alvastra-odeshog"), stop = route.legs[1].steps[0].start
        var follower = RouteFollower(route: route), simulator = DriveSimulator(seed: 4), stops = 0, noticed = false
        simulator.drive(route.path, to: stop - 900) { _, fix in stops += follower.update(fix).stopsReached; return true }
        simulator.drive(route.path, from: stop + 900) { _, fix in
            let update = follower.update(fix)
            stops += update.stopsReached
            noticed = noticed || update.isOffRoute
            return !noticed
        }
        #expect(noticed)
        #expect(stops == 0)
    }

    /// Another street, parallel to the route, that leads back to it further on.
    @Test func comesBackToTheRoute() throws {
        let route = try field([(0, 0), (400, 0), (400, 300), (1_500, 300), (1_500, 2_000)], stepsAt: [1, 2, 3])
        let detour = try #require(RoutePath(coordinates: [(0.0, 0.0), (900, 0), (900, 300), (1_500, 300), (1_500, 2_000)].map {
            moved(Coordinate(latitude: 58, longitude: 15), east: $0.0, north: $0.1) }, duration: 1))
        var follower = RouteFollower(route: route), simulator = DriveSimulator(seed: 5), wasOff = false, isOn = false
        simulator.drive(detour) { along, fix in
            let update = follower.update(fix)
            wasOff = wasOff || update.isOffRoute
            if along > 1_300 {
                isOn = !update.isOffRoute
                #expect(isOn && abs(update.position - (along - 100 - 0)) < 200)
            }
            return true
        }
        #expect(wasOff)
        #expect(isOn)
    }

    @Test func drivingTheWrongWay() throws {
        let route = try field([(0, 0), (3_000, 0)])
        var follower = RouteFollower(route: route), simulator = DriveSimulator(seed: 6), seconds = 0
        simulator.drive(route.path, to: 1_000) { _, fix in _ = follower.update(fix); return true }
        simulator.goStraight(from: route.path.coordinate(at: 1_000), course: 270, speed: 14, seconds: 30) { _, fix in
            seconds += 1
            return !follower.update(fix).isOffRoute
        }
        #expect(seconds <= 8)
    }

    /// No positions for three kilometers, as in a tunnel.
    @Test func findsTheCarAfterATunnel() throws {
        let route = try named("linkoping-norrkoping")
        var follower = RouteFollower(route: route), simulator = DriveSimulator(seed: 8), last: (Double, RouteFollower.Update)?
        simulator.drive(route.path, to: 15_000) { _, fix in _ = follower.update(fix); return true }
        simulator.wait(3_000 / simulator.speed)
        simulator.drive(route.path, from: 18_000, to: 19_000) { along, fix in
            let update = follower.update(fix)
            #expect(!update.isOffRoute)
            last = (along, update)
            return true
        }
        #expect(abs((last?.0 ?? 0) - (last?.1.position ?? 0)) < 40)
    }

    /// A poor position says nothing: no new route is asked for.
    @Test func ignoresPoorPositions() throws {
        let route = try field([(0, 0), (3_000, 0)])
        var follower = RouteFollower(route: route), simulator = DriveSimulator(seed: 9)
        simulator.drive(route.path, to: 1_000) { _, fix in _ = follower.update(fix); return true }
        for second in 1...30 {
            let update = follower.update(.init(coordinate: moved(route.path.coordinate(at: 1_000), east: 0, north: 400), course: 10, speed: 14, accuracy: 300, time: simulator.time + Double(second)))
            #expect(!update.isOffRoute)
            #expect(update.onRoad == nil)
        }
    }

    /// From a parking place the car may start far from the road, and it is not lost for that.
    @Test func startsBesideTheRoad() throws {
        let route = try field([(0, 0), (2_000, 0)])
        var follower = RouteFollower(route: route), simulator = DriveSimulator(seed: 10)
        let start = try #require(RoutePath(coordinates: [moved(route.path.coordinates[0], east: 20, north: 70), moved(route.path.coordinates[0], east: 30, north: 0), route.path.coordinates[1]], duration: 1))
        simulator.drive(start, to: 800) { _, fix in #expect(!follower.update(fix).isOffRoute); return true }
    }

    @Test func saysNothingTwiceAndNothingTooLate() throws {
        let route = try field([(0, 0), (600, 0), (600, 900)], stepsAt: [1])
        var follower = RouteFollower(route: route), simulator = DriveSimulator(seed: 11, drift: 1), said: [String] = []
        simulator.drive(route.path) { _, fix in follower.update(fix).announcement.map { said.append($0) }; return true }
        #expect(said == ["Om 200 meter 0", "Nu 0", "Om 200 meter 1", "Nu 1"])
        // Found first 120 meters before the turn: "Om 200 meter" is no longer true.
        follower = RouteFollower(route: route)
        said = []
        for (second, along) in stride(from: 480.0, through: 590, by: 10).enumerated() {
            let fix = RouteFollower.Fix(coordinate: route.path.coordinate(at: along), course: 90, speed: 10, time: Double(second))
            follower.update(fix).announcement.map { said.append($0) }
        }
        #expect(said == ["Nu 0"])
    }

    @Test func distancesAndTimesAddUp() throws {
        let route = try named("linkoping-norrkoping"), steps = route.legs.flatMap(\.steps)
        var follower = RouteFollower(route: route), simulator = DriveSimulator(seed: 12), first: RouteFollower.Update?
        simulator.drive(route.path) { _, fix in
            let update = follower.update(fix)
            first = first ?? update
            #expect(abs(update.position + update.distanceRemaining - route.path.length) < 1)
            #expect(update.stepDistanceRemaining <= steps[update.stepIndex].distance * 1.02 + 1)
            return true
        }
        #expect(abs((first?.durationRemaining ?? 0) - route.duration) < 15)
    }
}
