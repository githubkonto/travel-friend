import Foundation

/// One step of a route: a maneuver followed by the road driven after it.
public struct GuidanceStep: Sendable, Hashable {
    public var maneuver: String
    public var modifier: String?
    public var road: String
    public var distance: Double
    public var duration: TimeInterval

    public init(maneuver: String, modifier: String? = nil, road: String, distance: Double, duration: TimeInterval) {
        self.maneuver = maneuver; self.modifier = modifier; self.road = road
        self.distance = distance; self.duration = duration
    }
}

public struct UpcomingManeuver: Sendable, Hashable, Identifiable {
    /// Index of the step in the route.
    public var id: Int
    public var step: GuidanceStep
    /// Meters and seconds from the car to this maneuver.
    public var distance: Double
    public var time: TimeInterval
}

/// The next `count` maneuvers. A step's own maneuver is at its start, so the first
/// upcoming one belongs to the step after the current one.
public func upcomingManeuvers(steps: [GuidanceStep], currentIndex: Int, distanceRemaining: Double,
                              durationRemaining: TimeInterval, count: Int) -> [UpcomingManeuver] {
    guard steps.indices.contains(currentIndex), count > 0 else { return [] }
    var distance = max(0, distanceRemaining), time = max(0, durationRemaining)
    var result: [UpcomingManeuver] = []
    for index in steps.indices.dropFirst(currentIndex + 1) where result.count < count {
        // Leaving a stop is not a turn, and leaving a roundabout is part of entering it unless the car is already
        // inside. Their roads still count towards the next turn.
        let kind = steps[index].maneuver
        let insideRoundabout = index == currentIndex + 1
        if kind != "depart", !["exit roundabout", "exit rotary"].contains(kind) || insideRoundabout {
            result.append(UpcomingManeuver(id: index, step: steps[index], distance: distance, time: time))
        }
        distance += steps[index].distance
        time += steps[index].duration
    }
    return result
}
