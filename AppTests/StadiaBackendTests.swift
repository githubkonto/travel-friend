import CoreLocation
import Foundation
import Testing
import TravelCore
@testable import TravelFriend

/// Gives made-up routes: straight north along a road, with a turn to the east after `turn` meters for each stop.
@MainActor private final class FakeRoutes: RouteSource {
    struct Request { var origin: Coordinate, stops: [Coordinate], course: Double?, alternatives: Int }
    var requests: [Request] = []
    var failure: (any Error)?
    /// Keeps the answers back until it is set to false.
    var isWaiting = false
    var duration = 600.0

    func routes(from origin: Coordinate, to stops: [Coordinate], course: Double?, alternatives: Int) async throws -> [ValhallaRoute] {
        requests.append(Request(origin: origin, stops: stops, course: course, alternatives: alternatives))
        while isWaiting { try await Task.sleep(for: .milliseconds(5)) }
        if let failure { throw failure }
        return try (0...alternatives).map { try Self.route(from: origin, to: stops, name: $0 == 0 ? "Storgatan" : "Byvägen", duration: duration + Double($0) * 60) }
    }

    private static func encode(_ points: [Coordinate]) -> String {
        var text = "", last = (0, 0)
        for p in points {
            let now = (Int((p.latitude * 1e6).rounded()), Int((p.longitude * 1e6).rounded()))
            for delta in [now.0 - last.0, now.1 - last.1] {
                var v = delta < 0 ? ~(delta << 1) : delta << 1
                while v >= 32 { text.append(Character(UnicodeScalar(UInt8((32 | (v & 31)) + 63)))); v >>= 5 }
                text.append(Character(UnicodeScalar(UInt8(v + 63))))
            }
            last = now
        }
        return text
    }

    static func route(from origin: Coordinate, to stops: [Coordinate], name: String, duration: Double) throws -> ValhallaRoute {
        var here = origin, line = [origin], legs: [[String: Any]] = []
        for stop in stops {
            // North first, and then east or west.
            let corner = Coordinate(latitude: stop.latitude, longitude: here.longitude)
            func step(_ type: String, _ modifier: String, _ road: String, _ points: [Coordinate], _ text: String) -> [String: Any] {
                let meters = points[0].distance(to: points[1])
                return ["distance": meters, "duration": 60, "mode": "driving", "name": road, "geometry": encode(points), "maneuver": ["type": type, "modifier": modifier],
                        "voiceInstructions": text.isEmpty ? [] : [["distanceAlongGeometry": min(meters, 300), "announcement": text]]]
            }
            legs.append(["summary": name, "steps": [step("depart", "straight", name, [here, corner], "Om 300 meter, Sväng höger."), step("turn", "right", "Kyrkvägen", [corner, stop], ""),
                                                    step("arrive", "right", "Kyrkvägen", [stop, stop], "")],
                         "annotation": ["maxspeed": [["speed": 50, "unit": "km/h"], ["speed": 30, "unit": "km/h"]]]])
            line += [corner, stop]
            here = stop
        }
        let answer: [String: Any] = ["code": "Ok", "routes": [["distance": 1, "duration": duration, "geometry": encode(line), "legs": legs]]]
        return try ValhallaRoute.routes(from: JSONSerialization.data(withJSONObject: answer))[0]
    }
}

@MainActor @Suite struct StadiaBackendTests {
    private let source = FakeRoutes()
    private let backend: StadiaBackend
    /// 1,112 meters to the north and 590 to the east of where the car starts.
    private let goal = Stop(name: "Hemma hos Kim", detail: "Kyrkvägen 1", coordinate: Coordinate(latitude: 58.31, longitude: 15.01), isContact: true)

    init() { backend = StadiaBackend(source: source, phone: nil) }

    private func location(_ latitude: Double = 58.3, _ longitude: Double = 15, course: Double = 90, speed: Double = 20, accuracy: Double = 5) -> CLLocation {
        defer { Self.clock += 1 }
        return CLLocation(coordinate: .init(latitude: latitude, longitude: longitude), altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: 5,
                          course: course, speed: speed, timestamp: Date(timeIntervalSinceReferenceDate: Self.clock))
    }
    private static var clock = 800_000_000.0

    /// What the app is told about these positions.
    private func vehicles(_ locations: CLLocation...) -> [Vehicle] {
        var result: [Vehicle] = []
        backend.onEvent = { if case .vehicle(let vehicle) = $0 { result.append(vehicle) } }
        locations.forEach(backend.receive)
        return result
    }

    @Test func keepsTheCourseWhenStandingStill() {
        let seen = vehicles(location(course: 90), location(course: 200, speed: 0.3), location(course: -1, speed: -1))
        #expect(seen.map(\.course) == [90, 90, 90])
        #expect(seen.map(\.speed) == [20, 0.3, 0])
        #expect(backend.locations.value?.course == 90)
    }

    @Test func courseIsUnknownBeforeTheCarHasMoved() {
        #expect(vehicles(location(course: -1, speed: 0)).first?.course == nil)
    }

    @Test func badPositionsAreLeftOutExceptTheFirst() {
        #expect(vehicles(location(accuracy: -1)).isEmpty)
        let seen = vehicles(location(58.1, accuracy: 900), location(58.2, accuracy: 900), location(58.3))
        #expect(seen.map(\.coordinate.latitude) == [58.1, 58.3])
    }

    @Test func roadNameIsForgottenFurtherOn() {
        _ = vehicles(location(58.3))
        backend.sees(road: "Väg 50")
        // 0.001° is about 111 m.
        #expect(vehicles(location(58.301), location(58.302), location(58.304)).map(\.roadName) == ["Väg 50", "Väg 50", nil])
        backend.sees(road: nil)
        #expect(vehicles(location(58.304)).map(\.roadName) == [nil])
    }

    private final class Events {
        var all: [NavigationEvent] = []
        var vehicles: [Vehicle] { all.compactMap { if case .vehicle(let v) = $0 { v } else { nil } } }
        var guidance: [Guidance] { all.compactMap { if case .guidance(let g) = $0 { g } else { nil } } }
        var spoken: [String] { all.compactMap { if case .spoken(let t) = $0 { t } else { nil } } }
        var rerouting: [Bool] { all.compactMap { if case .rerouting(let r) = $0 { r } else { nil } } }
        var routes: Int { all.count { if case .route = $0 { true } else { false } } }
        var stops: Int { all.count { if case .reachedStop = $0 { true } else { false } } }
        var arrivals: Int { all.count { if case .arrived = $0 { true } else { false } } }
    }

    private func listen() -> Events {
        let events = Events()
        backend.onEvent = { events.all.append($0) }
        return events
    }

    private func settle(_ isDone: () -> Bool) async throws {
        for _ in 0..<400 where !isDone() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(isDone())
    }

    /// Drives one position a second.
    private func drive(north: ClosedRange<Double>, at longitude: Double = 15, speed: Double = 20) {
        for meters in stride(from: north.lowerBound, through: north.upperBound, by: speed) {
            backend.receive(location(58.3 + meters / 111_195, longitude, course: 0, speed: speed))
        }
    }

    private func drive(east: ClosedRange<Double>, at latitude: Double = 58.31, speed: Double = 20) {
        for meters in stride(from: east.lowerBound, through: east.upperBound, by: speed) {
            backend.receive(location(latitude, 15 + meters / (111_195 * cos(latitude * .pi / 180)), course: 90, speed: speed))
        }
    }

    private func start() async throws -> Events {
        backend.receive(location(course: 0, speed: 0))
        _ = try await backend.planRoutes(to: [goal])
        let events = listen()
        try backend.startGuidance()
        return events
    }

    @Test func plansWithOtherRoutesAndSendsNoNames() async throws {
        await #expect(throws: NavigationFailure.noPosition) { try await backend.planRoutes(to: [goal]) }
        backend.receive(location(course: 0, speed: 20))
        let options = try await backend.planRoutes(to: [goal])
        #expect(options.map(\.name) == ["Storgatan", "Byvägen", "Byvägen"])
        #expect(options.map(\.id) == [0, 1, 2])
        #expect(source.requests.map(\.course) == [0], "a moving car must not be told to turn around")
        #expect(backend.shownRoutes.value?.others.count == 2)
        await backend.selectRoute(1)
        #expect(backend.shownRoutes.value?.main.duration == 660)
        await backend.selectRoute(7)
        #expect(backend.shownRoutes.value?.main.duration == 660)
        backend.clearPlan()
        #expect(backend.shownRoutes.value == nil)
        #expect(throws: NavigationFailure.noRoute) { try backend.startGuidance() }
    }

    @Test func guidesToTheDestination() async throws {
        let events = try await start()
        #expect(events.routes == 1)
        #expect(events.guidance.count == 1, "the next turn is shown at once")
        #expect(events.guidance[0].steps.map(\.road) == ["Storgatan", "Kyrkvägen", "Hemma hos Kim"])
        // Ten meters beside the road, which is drawn on the road.
        drive(north: 20...1_100, at: 15.00017)
        let vehicle = try #require(events.vehicles.last)
        #expect(abs(vehicle.coordinate.longitude - 15) < 0.00001)
        #expect(vehicle.speedLimit == 50)
        #expect(vehicle.roadName == "Storgatan")
        #expect(events.spoken == ["Om 300 meter, sväng höger."])
        drive(east: 10...580)
        #expect(events.vehicles.last?.speedLimit == 30)
        #expect(events.vehicles.last?.roadName == "Kyrkvägen")
        #expect(events.arrivals == 1)
        #expect(events.rerouting.isEmpty)
        #expect(source.requests.count == 1)
        // Past the destination nothing more happens.
        drive(east: 600...1_200)
        #expect(events.arrivals == 1)
        #expect(source.requests.count == 1)
    }

    @Test func findsANewRouteAfterAWrongTurn() async throws {
        let events = try await start()
        drive(north: 0...400)
        drive(east: 20...160, at: 58.3 + 400 / 111_195)
        try await settle { events.routes == 2 }
        #expect(events.rerouting == [true])
        let request = try #require(source.requests.last)
        #expect(source.requests.count == 2)
        #expect(request.alternatives == 0)
        #expect(request.course == 90)
        #expect(request.stops == [goal.coordinate])
    }

    /// Without a connection the attempts go on, slower and slower, and the message disappears when the car finds back itself.
    @Test func keepsTryingAndStopsWhenBackOnTheRoute() async throws {
        let events = try await start()
        drive(north: 0...400)
        source.failure = URLError(.notConnectedToInternet)
        drive(east: 20...160, at: 58.3 + 400 / 111_195)
        try await settle { source.requests.count == 2 }
        // The next attempt waits a second.
        drive(east: 180...300, at: 58.3 + 400 / 111_195)
        try await Task.sleep(for: .milliseconds(50))
        #expect(source.requests.count == 2)
        drive(north: 600...900)
        #expect(events.rerouting == [true, false])
        try await Task.sleep(for: .milliseconds(1_200))
        #expect(source.requests.count == 2)
        #expect(events.routes == 1)
    }

    @Test func aStopOnTheWay() async throws {
        let events = try await start()
        drive(north: 0...100)
        let church = Stop(name: "Kyrkan", coordinate: Coordinate(latitude: 58.305, longitude: 15.002))
        try await backend.updateStops([church, goal])
        #expect(events.routes == 2)
        #expect(source.requests.last?.stops == [church.coordinate, goal.coordinate])
        #expect(backend.shownRoutes.value?.stops.count == 2)
        drive(north: 120...550)
        drive(east: 10...118, at: 58.305)
        drive(north: 556...700, at: 15.002)
        #expect(events.stops == 1)
        // After that a wrong turn leads to the destination only.
        drive(east: 140...300, at: 58.3063)
        try await settle { events.routes == 3 }
        #expect(source.requests.last?.stops == [goal.coordinate])
    }

    /// The five questions about detours during a trip must not change the trip.
    @Test func travelTimeLeavesTheTripAlone() async throws {
        let events = try await start()
        drive(north: 0...200)
        let before = events.all.count
        source.duration = 900
        #expect(try await backend.travelTime(to: [goal, goal]) == 900)
        #expect(events.all.count == before)
        #expect(backend.shownRoutes.value?.main.duration == 600)
    }

    /// The user ends the trip while an answer is on its way.
    @Test func lateAnswersAreForgotten() async throws {
        let events = try await start()
        drive(north: 0...200)
        source.isWaiting = true
        let change = Task { try await backend.updateStops([goal, goal]) }
        try await settle { source.requests.count == 2 }
        backend.stop()
        source.isWaiting = false
        try await change.value
        #expect(events.routes == 1)
        #expect(backend.shownRoutes.value == nil)
        drive(north: 220...300)
        #expect(events.vehicles.last?.speedLimit == nil)
    }

    /// The speed limit is not known without a route, so it must not be shown.
    @Test func hasNoSpeedLimit() { #expect(vehicles(location()).first?.speedLimit == nil) }

    private func makeTrip() throws -> TripModel {
        let store = UserDefaults(suiteName: "stadia-tests")!
        store.removePersistentDomain(forName: "stadia-tests")
        return TripModel(backend: backend, settings: AppSettings(store: store), database: nil)
    }

    private let abbey = PlaceCandidate(place: Place(id: 1, name: "Alvastra", category: .culture, kind: "ruins", coordinate: Coordinate(latitude: 58.31, longitude: 15.01), score: 1),
                                       distanceAhead: 5_000, offset: 300, timeAhead: 240, detour: 120)

    /// "Kör hit" while exploring.
    @Test func drivesToAPlaceWhileExploring() async throws {
        let trip = try makeTrip()
        trip.startExploring()
        backend.receive(location(course: 0))
        await trip.add(abbey)
        #expect(trip.phase == .driving)
        backend.receive(location(58.301, course: 0))
        #expect(trip.guidance?.steps.last?.road == "Alvastra")
        trip.endTrip()
        #expect(backend.shownRoutes.value == nil)
    }

    /// Without a route the app says so and goes on exploring.
    @Test func drivingToAPlaceFailsGently() async throws {
        let trip = try makeTrip()
        trip.startExploring()
        backend.receive(location(course: 0))
        source.failure = ValhallaError.noRoute
        await trip.add(abbey)
        #expect(trip.problem == .noRoute)
        #expect(trip.phase == .exploring)
        #expect(trip.stops.isEmpty)
        trip.endTrip()
    }
}
