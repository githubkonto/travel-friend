import Testing
@testable import TravelCore

@Suite struct GeometryTests {
    @Test func distanceStockholmToLinkoping() {
        let d = Coordinate(latitude: 59.3293, longitude: 18.0686).distance(to: Coordinate(latitude: 58.4108, longitude: 15.6214))
        #expect(abs(d - 175_000) < 3_000)
    }

    @Test func bearings() {
        let origin = Coordinate(latitude: 58, longitude: 15)
        #expect(abs(origin.bearing(to: Coordinate(latitude: 59, longitude: 15))) < 0.01)
        #expect(abs(origin.bearing(to: Coordinate(latitude: 58, longitude: 14)) - 270) < 1)
        #expect(bearingDifference(350, 10) == 20)
        #expect(bearingDifference(10, 190) == 180)
    }

    @Test func routeRejectsDegenerateInput() {
        let c = Coordinate(latitude: 58, longitude: 15)
        #expect(RoutePath(coordinates: [], duration: 0) == nil)
        #expect(RoutePath(coordinates: [c], duration: 0) == nil)
        #expect(RoutePath(coordinates: [c, c], duration: 0) == nil)
    }

    @Test func chunksCoverEverySegmentOnce() {
        let route = northRoute()
        #expect(route.chunks.flatMap { Array($0.segments) } == Array(0..<100))
    }

    @Test func projectionAndInverse() {
        let route = northRoute()
        let p = route.project(Coordinate(latitude: 58.505, longitude: 15.02))
        #expect(abs(p.distanceAlong - route.length * 0.505) < 20)
        #expect(abs(p.offset - 1_162) < 15)
        #expect(abs(route.coordinate(at: p.distanceAlong).latitude - 58.505) < 0.0002)
        #expect(route.coordinate(at: -5) == route.coordinates.first)
        #expect(abs(route.coordinate(at: 1e9).latitude - 59) < 1e-9)
    }
}

@Suite struct PathPointsTests {
    @Test func cutsTheLineAtBothEnds() throws {
        let corner = [(58.0, 15.0), (58.01, 15.0), (58.02, 15.0)].map { Coordinate(latitude: $0.0, longitude: $0.1) }
        let path = try #require(RoutePath(coordinates: corner, duration: 1)), half = path.cumulative[1]
        let part = path.points(from: half / 2, to: half * 1.5)
        #expect(part.count == 3)
        #expect(part[1] == corner[1])
        #expect(abs(part[0].latitude - 58.005) < 1e-6 && abs(part[2].latitude - 58.015) < 1e-6)
        #expect(path.points(from: -10, to: .infinity) == corner)
        #expect(path.points(from: half, to: path.length) == Array(corner[1...]))
        #expect(path.points(from: path.length, to: path.length).isEmpty)
    }
}
