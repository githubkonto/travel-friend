import Foundation

/// A route line that can answer "where along the route is this point?" quickly.
public struct RoutePath: Sendable {
    public struct Projection: Hashable, Sendable {
        /// Meters from the start of the route.
        public var distanceAlong: Double
        /// Straight-line meters from the route.
        public var offset: Double
    }

    struct Chunk: Sendable {
        var segments: Range<Int>
    }

    public let coordinates: [Coordinate]
    public let cumulative: [Double]
    public let duration: TimeInterval
    /// In km/h, one for each segment between two points. Empty when nothing is known.
    public let speedLimits: [Int?]
    /// Where the route is on a ferry, in meters from the start.
    public var ferries: [ClosedRange<Double>] = []
    let chunks: [Chunk]

    public var length: Double { cumulative.last ?? 0 }

    /// Returns nil when there are fewer than two points or the route has no length.
    public init?(coordinates: [Coordinate], duration: TimeInterval, speedLimits: [Int?] = [], chunkLength: Double = 8_000) {
        guard coordinates.count >= 2 else { return nil }
        var cumulative = [0.0]
        cumulative.reserveCapacity(coordinates.count)
        for i in 1..<coordinates.count {
            cumulative.append(cumulative[i - 1] + coordinates[i - 1].distance(to: coordinates[i]))
        }
        guard let total = cumulative.last, total > 0 else { return nil }

        var chunks: [Chunk] = []
        var start = 0
        for i in 1..<coordinates.count where cumulative[i] - cumulative[start] >= chunkLength || i == coordinates.count - 1 {
            chunks.append(Chunk(segments: start..<i))
            start = i
        }
        self.coordinates = coordinates
        self.cumulative = cumulative
        self.duration = duration
        // A list that does not fit the line would put limits in the wrong places.
        self.speedLimits = speedLimits.count == coordinates.count - 1 ? speedLimits : []
        self.chunks = chunks
    }

    /// Finds `ferries` from the steps of the route. They are measured a little differently from the line, so they are fitted to its length.
    public mutating func markFerries(steps: [(distance: Double, isFerry: Bool)]) {
        let total = steps.reduce(0) { $0 + $1.distance }
        let scale = total > 0 ? length / total : 1
        var position = 0.0
        ferries = []
        for step in steps {
            let end = position + step.distance * scale
            if step.isFerry, end > position {
                if let last = ferries.last, position - last.upperBound < 50 {
                    ferries[ferries.count - 1] = last.lowerBound...end
                } else {
                    ferries.append(position...end)
                }
            }
            position = end
        }
    }

    /// Nearest point within a range of segments. Uses a local flat projection,
    /// which is accurate to well under a percent at the distances used here.
    func project(_ point: Coordinate, segments: Range<Int>) -> Projection {
        let kLat = Coordinate.metersPerDegree
        let kLon = kLat * cos(point.latitude * .pi / 180)
        var best = Double.infinity, bestAlong = 0.0
        for i in segments {
            let a = coordinates[i], b = coordinates[i + 1]
            let ax = (a.longitude - point.longitude) * kLon, ay = (a.latitude - point.latitude) * kLat
            let dx = (b.longitude - a.longitude) * kLon, dy = (b.latitude - a.latitude) * kLat
            let squared = dx * dx + dy * dy
            let t = squared > 0 ? min(1, max(0, -(ax * dx + ay * dy) / squared)) : 0
            let x = ax + t * dx, y = ay + t * dy
            let d = x * x + y * y
            if d < best {
                best = d
                bestAlong = cumulative[i] + t * (cumulative[i + 1] - cumulative[i])
            }
        }
        return Projection(distanceAlong: bestAlong, offset: best.squareRoot())
    }

    public func project(_ point: Coordinate) -> Projection {
        project(point, segments: 0..<(coordinates.count - 1))
    }

    /// Where the car is on the route, looked for only near where it should be. Right also when the route passes the same road twice.
    /// - Returns: nil when the car is not on the route there.
    public func position(of point: Coordinate, near distance: Double, within reach: Double = 5_000, width: Double = 100) -> Double? {
        let first = max(0, (cumulative.firstIndex { $0 >= distance - reach } ?? 0) - 1)
        let last = cumulative.lastIndex { $0 <= distance + reach } ?? 0
        guard first < min(last + 1, coordinates.count - 1) else { return nil }
        let hit = project(point, segments: first..<min(last + 1, coordinates.count - 1))
        return hit.offset <= width ? hit.distanceAlong : nil
    }

    /// The segment that contains a distance, by its first point.
    private func segment(at distance: Double) -> Int {
        var low = 0, high = cumulative.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if cumulative[mid] <= distance { low = mid } else { high = mid }
        }
        return low
    }

    /// The speed limit in km/h, when it is known there.
    public func speedLimit(at distance: Double) -> Int? {
        speedLimits.isEmpty ? nil : speedLimits[segment(at: min(max(0, distance), length))]
    }

    public func coordinate(at distance: Double) -> Coordinate {
        let d = min(max(0, distance), length)
        let low = segment(at: d), high = low + 1
        let span = cumulative[high] - cumulative[low]
        let t = span > 0 ? (d - cumulative[low]) / span : 0
        let a = coordinates[low], b = coordinates[high]
        return Coordinate(latitude: a.latitude + (b.latitude - a.latitude) * t,
                          longitude: a.longitude + (b.longitude - a.longitude) * t)
    }

    /// The part of the line between two distances, for drawing.
    public func points(from start: Double, to end: Double) -> [Coordinate] {
        let start = max(0, start), end = min(length, end)
        guard end > start else { return [] }
        var i = segment(at: start) + 1, points = [coordinate(at: start)]
        while i < coordinates.count, cumulative[i] < end {
            if cumulative[i] > start { points.append(coordinates[i]) }
            i += 1
        }
        return points + [coordinate(at: end)]
    }
}
