import CoreLocation
import Testing
import TravelCore
@testable import TravelFriend

@MainActor @Suite struct StadiaBackendTests {
    private let backend = StadiaBackend(phone: nil)

    private func location(_ latitude: Double = 58.3, course: Double = 90, speed: Double = 20, accuracy: Double = 5) -> CLLocation {
        CLLocation(coordinate: .init(latitude: latitude, longitude: 15), altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: 5,
                   course: course, speed: speed, timestamp: .now)
    }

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

    /// The speed limit is not known, so it must not be shown.
    @Test func hasNoSpeedLimit() { #expect(vehicles(location()).first?.speedLimit == nil) }

    @Test func routesAreNotReadyAndSaySo() async {
        let stop = Stop(name: "Motala", coordinate: Coordinate(latitude: 58.538, longitude: 15.036))
        await #expect(throws: NavigationFailure.noRoute) { try await backend.planRoutes(to: [stop]) }
        await #expect(throws: NavigationFailure.noRoute) { try await backend.travelTime(to: [stop]) }
        #expect(throws: NavigationFailure.noRoute) { try backend.startGuidance() }
    }

    /// "Kör hit" while exploring: the app says that there is no route and goes on exploring.
    @Test func drivingToAPlaceFailsGently() async throws {
        let store = UserDefaults(suiteName: "stadia-tests")!
        store.removePersistentDomain(forName: "stadia-tests")
        let trip = TripModel(backend: backend, settings: AppSettings(store: store), database: nil)
        trip.startExploring()
        let place = Place(id: 1, name: "Alvastra", category: .culture, kind: "ruins", coordinate: Coordinate(latitude: 58.29, longitude: 14.67), score: 1)
        await trip.add(PlaceCandidate(place: place, distanceAhead: 5_000, offset: 300, timeAhead: 240, detour: 120))
        #expect(trip.problem == .noRoute)
        #expect(trip.phase == .exploring)
        #expect(trip.stops.isEmpty)
        trip.endTrip()
    }
}
