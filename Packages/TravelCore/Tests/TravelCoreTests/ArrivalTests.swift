import Testing
@testable import TravelCore

@Suite struct ArrivalTests {
    /// One value a second. Returns the seconds at which the answer changed.
    private func changes(_ drive: [(kmh: Double, distance: Double)]) -> [Int] {
        var detector = ArrivalDetector(), last = false, result: [Int] = []
        for (second, moment) in drive.enumerated() {
            let there = detector.update(now: Double(second), speed: moment.kmh / 3.6, distance: moment.distance)
            if there != last { result.append(second) }
            last = there
        }
        return result
    }

    private func stand(_ seconds: Int, _ distance: Double) -> [(kmh: Double, distance: Double)] { Array(repeating: (0, distance), count: seconds) }

    @Test func parkingBeforeTheDestinationIsArriving() {
        // From a real trip: parked about 50 m from the destination.
        #expect(changes([(22, 90), (20, 80), (17, 70), (10, 60), (5, 52), (2, 50)] + stand(12, 48)) == [13])
    }

    @Test func aRedLightNearTheDestinationDoesNotEndTheTrip() {
        #expect(changes([(40, 200)] + stand(6, 120) + [(20, 100), (20, 90)]).isEmpty)
        #expect(changes([(40, 200)] + stand(20, 120) + [(5, 118), (20, 100), (20, 90)]) == [9, 22])
        // Parks after that.
        #expect(changes([(40, 200)] + stand(20, 120) + [(20, 100), (20, 60)] + stand(12, 40)) == [9, 21, 31])
    }

    @Test func standingFarAwayOrBeforeTheStartIsNotArriving() {
        #expect(changes([(40, 900)] + stand(60, 300)).isEmpty)
        #expect(changes(stand(60, 100)).isEmpty, "the car has not left yet")
    }

    @Test func leavingLongAfterwardsDoesNotResumeTheTrip() {
        #expect(changes([(40, 200)] + stand(200, 40) + [(30, 60), (30, 90)]) == [9])
    }
}

@Suite struct RouteKeeperTests {
    /// Calls outside #expect, which cannot change a value.
    private func ask(_ keeper: inout RouteKeeper<String>, _ id: String, _ now: Double) -> RouteKeeper<String>.Answer { keeper.progress(on: id, now: now) }
    private func follow(_ keeper: inout RouteKeeper<String>, _ id: String) -> Bool { keeper.follow(id) }

    @Test func theOldRouteNeverComesBackAfterANewOne() {
        var keeper = RouteKeeper<String>()
        #expect(follow(&keeper, "old"))
        #expect(ask(&keeper, "old", 0) == .current)
        // The order seen in a real trip: the new route, then the old one again for five seconds.
        #expect(ask(&keeper, "new", 62.11) == .other, "not announced yet")
        #expect(follow(&keeper, "new"))
        #expect(ask(&keeper, "new", 62.11) == .current)
        #expect(ask(&keeper, "old", 62.12) == .other)
        #expect(ask(&keeper, "old", 63.2) == .onlyDistances)
        #expect(!follow(&keeper, "new"))
        #expect(ask(&keeper, "new", 67.2) == .current)
        #expect(keeper.current == "new")
    }

    @Test func distancesAreNotMixedBeforeTheNewRouteIsInUse() {
        var keeper = RouteKeeper<String>()
        _ = keeper.follow("old")
        _ = keeper.progress(on: "old", now: 0)
        _ = keeper.follow("new")
        #expect(ask(&keeper, "old", 100) == .other)
    }

    @Test func aRouteMayBeChosenAgain() {
        var keeper = RouteKeeper<String>()
        _ = keeper.follow("a"); _ = keeper.follow("b")
        #expect(follow(&keeper, "a"))
        #expect(ask(&keeper, "a", 0) == .current)
        keeper.reset()
        #expect(follow(&keeper, "a"))
    }
}
