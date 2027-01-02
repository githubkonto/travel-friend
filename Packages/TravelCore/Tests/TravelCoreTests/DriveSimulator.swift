import Foundation
@testable import TravelCore

/// Always the same numbers, so that a test that fails fails again.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func normal() -> Double {
        (-2 * log(Double.random(in: 1e-12...1, using: &self))).squareRoot() * cos(2 * .pi * Double.random(in: 0...1, using: &self))
    }
}

func moved(_ c: Coordinate, east: Double, north: Double) -> Coordinate {
    Coordinate(latitude: c.latitude + north / Coordinate.metersPerDegree,
               longitude: c.longitude + east / (Coordinate.metersPerDegree * cos(c.latitude * .pi / 180)))
}

/// Drives a car once a second along a line, with an error in the position that drifts slowly, as that of a phone does.
struct DriveSimulator {
    /// Meters, in each direction, for about two positions of three.
    var drift: Double
    /// GPS_DRIFT tries the drives with larger errors.
    static let usualDrift = ProcessInfo.processInfo.environment["GPS_DRIFT"].flatMap(Double.init) ?? 5
    private var random: SeededRandom
    private var error = (east: 0.0, north: 0.0)
    private(set) var time = 0.0
    private(set) var speed = 0.0

    init(seed: UInt64, drift: Double = usualDrift, startingAt time: Double = 0) {
        random = SeededRandom(state: seed)
        self.drift = drift
        self.time = time
        error = (random.normal() * drift, random.normal() * drift)
    }

    mutating func fix(at place: Coordinate, course: Double, speed: Double) -> RouteFollower.Fix {
        let keep = exp(-1.0 / 45), new = drift * (1 - keep * keep).squareRoot()
        error = (error.east * keep + random.normal() * new, error.north * keep + random.normal() * new)
        let seen = moved(place, east: error.east + random.normal() * 0.6, north: error.north + random.normal() * 0.6)
        return .init(coordinate: seen, course: speed < 1 ? nil : (course + random.normal() * 2 + 360).truncatingRemainder(dividingBy: 360),
                     speed: max(0, speed + random.normal() * 0.2), accuracy: drift <= 5 ? 5 : drift * 1.4, time: time)
    }

    /// Calls `body` with where the car really is and what the phone sees, until it returns false or the line ends.
    mutating func drive(_ path: RoutePath, from start: Double = 0, to end: Double = .infinity, standingAt stops: [Double: Int] = [:],
                        _ body: (Double, RouteFollower.Fix) -> Bool) {
        let slow = Self.turns(of: path), end = min(end, path.length)
        var along = start, waits = stops
        while along < end {
            let onFerry = path.ferries.contains { $0.contains(along) }
            var wanted = onFerry ? 5 : Double(path.speedLimit(at: along) ?? 50) / 3.6
            for turn in slow where turn.at > along - 10 && turn.at < along + 250 {
                wanted = min(wanted, (turn.speed * turn.speed + 2 * 2 * max(0, turn.at - along)).squareRoot())
            }
            speed += min(2, max(-4, wanted - speed))
            let before = along
            along = min(end, along + max(1, speed))
            if let stop = waits.keys.first(where: { before < $0 && $0 <= along }), let seconds = waits.removeValue(forKey: stop) {
                along = stop
                speed = 0
                for _ in 0..<seconds {
                    time += 1
                    guard body(along, fix(at: path.coordinate(at: along), course: 0, speed: 0)) else { return }
                }
            }
            time += 1
            let here = path.coordinate(at: along)
            guard body(along, fix(at: here, course: path.coordinate(at: along - 6).bearing(to: path.coordinate(at: along + 2)), speed: speed)) else { return }
        }
    }

    /// Goes straight on, whatever the road does.
    mutating func goStraight(from place: Coordinate, course: Double, speed: Double, seconds: Int, _ body: (Coordinate, RouteFollower.Fix) -> Bool) {
        self.speed = speed
        var here = place
        for _ in 0..<seconds {
            time += 1
            here = moved(here, east: sin(course * .pi / 180) * speed, north: cos(course * .pi / 180) * speed)
            guard body(here, fix(at: here, course: course, speed: speed)) else { return }
        }
    }

    mutating func wait(_ seconds: Double) { time += seconds }

    /// Where the line bends, and how fast a car can take it.
    private static func turns(of path: RoutePath) -> [(at: Double, speed: Double)] {
        path.cumulative.indices.dropFirst().dropLast().compactMap { i in
            let at = path.cumulative[i]
            let bend = bearingDifference(path.coordinate(at: at - 15).bearing(to: path.coordinates[i]), path.coordinates[i].bearing(to: path.coordinate(at: at + 15)))
            return bend > 20 ? (at, max(4, 16 - bend / 8)) : nil
        }
    }
}
