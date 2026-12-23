import Foundation
import Testing
@testable import TravelCore

@Suite struct GuidanceTests {
    let steps = [
        GuidanceStep(maneuver: "depart", road: "Storgatan", distance: 1_000, duration: 60),
        GuidanceStep(maneuver: "turn", modifier: "left", road: "Väg 23", distance: 5_000, duration: 240),
        GuidanceStep(maneuver: "roundabout", road: "E4", distance: 20_000, duration: 700),
        GuidanceStep(maneuver: "arrive", road: "", distance: 0, duration: 0),
    ]

    @Test func timesAccumulateFromTheCar() {
        let next = upcomingManeuvers(steps: steps, currentIndex: 0, distanceRemaining: 400, durationRemaining: 25, count: 3)
        #expect(next.map(\.step.road) == ["Väg 23", "E4", ""])
        #expect(next.map(\.distance) == [400, 5_400, 25_400])
        #expect(next.map(\.time) == [25, 265, 965])
    }

    @Test func stopsAtTheEndOfTheRoute() {
        #expect(upcomingManeuvers(steps: steps, currentIndex: 2, distanceRemaining: 1, durationRemaining: 1, count: 5).count == 1)
        #expect(upcomingManeuvers(steps: steps, currentIndex: 3, distanceRemaining: 0, durationRemaining: 0, count: 5).isEmpty)
        #expect(upcomingManeuvers(steps: steps, currentIndex: 9, distanceRemaining: 0, durationRemaining: 0, count: 5).isEmpty)
        #expect(upcomingManeuvers(steps: steps, currentIndex: 0, distanceRemaining: 0, durationRemaining: 0, count: 0).isEmpty)
    }

    @Test func leavingAStopIsNotATurnButItsRoadCounts() {
        let leg2 = [GuidanceStep(maneuver: "depart", road: "Hamngatan", distance: 300, duration: 40),
                    GuidanceStep(maneuver: "turn", modifier: "right", road: "Väg 50", distance: 100, duration: 10)]
        let next = upcomingManeuvers(steps: steps + leg2, currentIndex: 2, distanceRemaining: 100, durationRemaining: 5, count: 5)
        #expect(next.map(\.step.road) == ["", "Väg 50"])
        #expect(next.map(\.time) == [5, 45])
        #expect(next.map(\.distance) == [100, 400])
    }

    @Test func leavingARoundaboutIsOnlyShownInsideIt() {
        let steps = [GuidanceStep(maneuver: "depart", road: "A", distance: 500, duration: 50),
                     GuidanceStep(maneuver: "roundabout", road: "B", distance: 30, duration: 5),
                     GuidanceStep(maneuver: "exit roundabout", road: "B", distance: 1_000, duration: 60),
                     GuidanceStep(maneuver: "turn", road: "C", distance: 10, duration: 1)]
        let before = upcomingManeuvers(steps: steps, currentIndex: 0, distanceRemaining: 100, durationRemaining: 10, count: 3)
        #expect(before.map(\.step.road) == ["B", "C"])
        #expect(before.map(\.time) == [10, 75])
        let inside = upcomingManeuvers(steps: steps, currentIndex: 1, distanceRemaining: 10, durationRemaining: 2, count: 3)
        #expect(inside.map(\.step.maneuver) == ["exit roundabout", "turn"])
    }

    @Test(arguments: [(42.0, "40 m"), (320, "300 m"), (980, "1 km"), (1_240, "1,2 km"), (9_960, "10 km"), (12_400, "12 km")])
    func distances(meters: Double, text: String) { #expect(TravelFormat.distance(meters) == text) }

    @Test func clockAlwaysHasTwoDigits() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        #expect(TravelFormat.clock(Date(timeIntervalSince1970: 54_060), calendar: utc) == "15:01")
        #expect(TravelFormat.clock(Date(timeIntervalSince1970: 300), calendar: utc) == "00:05")
    }

    @Test(arguments: [(24.0, "20 s"), (58, "1 min"), (359, "6 min"), (3_600, "1 tim"), (3_930, "1 tim 6 min")])
    func durations(seconds: Double, text: String) { #expect(TravelFormat.duration(seconds) == text) }
}
