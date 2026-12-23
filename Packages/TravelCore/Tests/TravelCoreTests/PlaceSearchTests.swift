import Testing
@testable import TravelCore

@Suite struct PlaceSearchTests {
    @Test func corridorKeepsNearbyPlacesInDrivingOrder() throws {
        let store = try makeStore([place(1, 58.8, 15.05), place(2, 58.2, 15.0), place(3, 58.5, 16.0)])
        let found = try CorridorSearch(store: store).candidates(along: northRoute(), width: 5_000)
        #expect(found.map(\.id) == [2, 1])
        #expect(abs(found[0].timeAhead - 800) < 5)
    }

    @Test func corridorSkipsWhatIsBehindOrTooFarAhead() throws {
        let store = try makeStore([place(1, 58.1, 15), place(2, 58.5, 15), place(3, 58.9, 15)])
        let route = northRoute()
        let found = try CorridorSearch(store: store).candidates(along: route, from: route.length * 0.3, lookahead: route.length * 0.3)
        #expect(found.map(\.id) == [2])
        #expect(abs(found[0].distanceAhead - route.length * 0.2) < 20)
    }

    @Test func routeEndsIncludePlacesJustPastThem() throws {
        let store = try makeStore([place(1, 57.99, 15), place(2, 59.01, 15)])
        let found = try CorridorSearch(store: store).candidates(along: northRoute(), width: 2_000)
        #expect(found.map(\.id) == [1, 2])
        #expect(try CorridorSearch(store: store).candidates(along: northRoute(), from: northRoute().length).isEmpty)
    }

    @Test func loopStillFindsPlaceOnTheWayBack() throws {
        // Out and back on the same road: after passing the place once, it is ahead again.
        let out = (0..<51).map { Coordinate(latitude: 58 + Double($0) * 0.01, longitude: 15) }
        let route = RoutePath(coordinates: out + out.dropLast().reversed(), duration: 4_000)!
        let search = CorridorSearch(store: try makeStore([place(1, 58.2, 15.001)]))
        #expect(try search.candidates(along: route).count == 1)
        let back = try search.candidates(along: route, from: route.length * 0.5)
        #expect(back.count == 1)
        #expect(abs(back[0].distanceAhead - route.length * 0.3) < 100)
    }

    @Test func emptyAreaGivesNothing() throws {
        let store = try makeStore([place(1, 65, 18)])
        #expect(try CorridorSearch(store: store).candidates(along: northRoute()).isEmpty)
        #expect(try AheadSearch(store: store).candidates(from: Coordinate(latitude: 58, longitude: 15), course: 0, speed: 25).isEmpty)
    }

    @Test func aheadIgnoresPlacesBehindAndBesides() throws {
        let store = try makeStore([place(1, 58.05, 15), place(2, 57.95, 15), place(3, 58, 15.1), place(4, 58.3, 15)])
        let found = try AheadSearch(store: store).candidates(from: Coordinate(latitude: 58, longitude: 15), course: 0, speed: 25)
        #expect(found.map(\.id) == [1])
    }

    @Test func filtersOnCategoryAndScore() throws {
        let store = try makeStore([place(1, 58.1, 15, category: .food), place(2, 58.2, 15, score: 0.1), place(3, 58.3, 15)])
        let found = try CorridorSearch(store: store).candidates(along: northRoute(), minimumScore: 0.3, categories: [.culture])
        #expect(found.map(\.id) == [3])
    }

    @Test func missingDatabaseThrows() {
        #expect(throws: PlaceStoreError.self) { try PlaceStore(url: .init(filePath: "/nope/places.sqlite")) }
    }
}
