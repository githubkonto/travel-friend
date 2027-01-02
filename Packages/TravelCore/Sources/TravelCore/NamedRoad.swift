import Foundation

/// A road with the name that is shown for it.
public struct NamedRoad: Sendable {
    public var name: String
    public var line: [Coordinate]

    public init(name: String, line: [Coordinate]) { self.name = name; self.line = line }
}

/// The road a car is on, judged by its position and course. nil when that is not clear: no name is better than a wrong one.
public func nameOfRoad(at position: Coordinate, course: Double, among roads: [NamedRoad], within reach: Double = 20) -> String? {
    guard course >= 0 else { return nil }
    let kLat = Coordinate.metersPerDegree, kLon = kLat * cos(position.latitude * .pi / 180)
    var nearest: [String: Double] = [:]
    for road in roads {
        for (a, b) in zip(road.line, road.line.dropFirst()) {
            let ax = (a.longitude - position.longitude) * kLon, ay = (a.latitude - position.latitude) * kLat
            let dx = (b.longitude - a.longitude) * kLon, dy = (b.latitude - a.latitude) * kLat
            let squared = dx * dx + dy * dy
            guard squared > 0 else { continue }
            let t = min(1, max(0, -(ax * dx + ay * dy) / squared))
            let distance = hypot(ax + t * dx, ay + t * dy)
            guard distance <= reach, distance < nearest[road.name] ?? .infinity else { continue }
            // A crossing road is near too, but goes another way. The line may be drawn in either direction.
            let difference = bearingDifference(atan2(dx, dy) * 180 / .pi, course)
            if min(difference, 180 - difference) <= 30 { nearest[road.name] = distance }
        }
    }
    let sorted = nearest.sorted { $0.value < $1.value }
    guard let best = sorted.first else { return nil }
    // Two roads side by side cannot be told apart by GPS.
    if sorted.count > 1, sorted[1].value - best.value < 8 { return nil }
    return best.key
}
