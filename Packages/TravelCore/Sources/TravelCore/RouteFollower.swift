import Foundation

/// Follows a car along a route: where it is, which step comes next, what to say, and whether it has left the route.
/// A new route needs a new follower.
public struct RouteFollower: Sendable {
    /// Tune here after test drives.
    public struct Config: Sendable {
        /// Meters from the line that still count as being on the road. Map, road width and position all add to it.
        public var width: Double = 30
        /// The same when the car drives the way the road goes, which a car that has turned off seldom does.
        public var alongWidth: Double = 45
        public var sameCourse: Double = 15
        /// How many times the stated accuracy the position may be wrong.
        public var accuracyFactor = 3.0
        /// A ferry does not keep to its line.
        public var ferryWidth: Double = 1_500
        /// Positions worse than this say nothing about which road the car is on.
        public var worstAccuracy: Double = 50
        /// Further than this from the line, and than the position may be wrong, a car that gets no further along the route has probably turned off.
        public var stallWidth: Double = 12
        /// Meters per second. Slower than this the course is uncertain.
        public var movingSpeed = 3.0
        /// Degrees between the course of the car and that of the road.
        public var wrongWay: Double = 120
        public var rejoinCourse: Double = 35
        /// Seconds of doubt before the car counts as off the route, and before it counts as back on a later part of it.
        public var patience: TimeInterval = 1
        public var wrongWayPatience: TimeInterval = 5
        public var rejoinPatience: TimeInterval = 2
        /// How far ahead and behind the car is looked for, besides what it can have driven since the last position.
        public var reach: Double = 300
        public var backwards: Double = 60
        /// Small steps backwards are errors in the position.
        public var jitter: Double = 15
        /// How close to a stop the car must have been for it to count, when it turned back before the very end.
        public var stopDistance: Double = 150
        public var stopStandstill: TimeInterval = 8
        /// This close to the end is there.
        public var arrivalDistance: Double = 20

        public init() {}
    }

    /// A position of the car.
    public struct Fix: Sendable {
        public var coordinate: Coordinate
        public var course: Double?
        /// Meters per second.
        public var speed: Double
        public var accuracy: Double
        /// Seconds on any clock that only goes forwards.
        public var time: TimeInterval

        public init(coordinate: Coordinate, course: Double?, speed: Double, accuracy: Double = 5, time: TimeInterval) {
            self.coordinate = coordinate; self.course = course; self.speed = speed; self.accuracy = accuracy; self.time = time
        }
    }

    public struct Update: Sendable, Equatable {
        /// Meters along the route.
        public var position: Double
        /// The car on the road, or nil when it is not certain that it is there.
        public var onRoad: Coordinate?
        public var roadCourse: Double?
        /// Meters between the position of the phone and the route.
        public var offset: Double
        /// Index among all steps of the route, across stops.
        public var stepIndex: Int
        public var stepDistanceRemaining: Double
        public var stepDurationRemaining: TimeInterval
        public var distanceRemaining: Double
        public var durationRemaining: TimeInterval
        /// To be read aloud now.
        public var announcement: String?
        /// Stops passed since the last update, not counting the destination.
        public var stopsReached = 0
        public var isOffRoute = false
        public var hasArrived = false
    }

    private struct Step {
        var start, end: Double
        var duration: TimeInterval
        var announcements: [ValhallaRoute.Announcement]
    }

    private struct Match {
        var along, offset, turned: Double
        var coordinate: Coordinate
        var course: Double
    }

    public let path: RoutePath
    private let config: Config
    private let steps: [Step]
    /// Meters along the route to each stop, the destination last.
    private let stops: [Double]
    private var nextStop = 0
    private var position = 0.0
    private var last: Fix?
    /// Until the car has been on the route, as on a parking place, it may be as far from it as when it started.
    private var startOffset: Double?
    private var doubtSince: TimeInterval?
    private var wrongWaySince: TimeInterval?
    private var rejoinSince: TimeInterval?
    private var stoodSince: TimeInterval?
    /// What the car has driven and how far along the route it got by that, lately.
    private var progress: [(time: TimeInterval, driven: Double, position: Double)] = []
    private var driven = 0.0
    /// The announcement spoken last, by step and number.
    private var spoken: (step: Int, number: Int)?
    private var hasArrived = false
    private var isOffRoute = false

    public init(route: ValhallaRoute, config: Config = Config()) {
        path = route.path
        self.config = config
        let all = route.legs.flatMap(\.steps)
        steps = all.indices.map { i in
            Step(start: all[i].start, end: i + 1 < all.count ? all[i + 1].start : route.path.length, duration: all[i].duration,
                 // The nearest to the turn last.
                 announcements: all[i].announcements.sorted { $0.distance > $1.distance })
        }
        var stops: [Double] = [], count = 0
        for leg in route.legs {
            count += leg.steps.count
            stops.append(count < all.count ? all[count].start : route.path.length)
        }
        self.stops = stops
    }

    public mutating func update(_ fix: Fix) -> Update {
        let passed = last.map { max(0, fix.time - $0.time) } ?? 0
        let moved = last.map { max($0.speed, fix.speed) * passed } ?? 0
        defer { last = fix }
        guard !hasArrived else { return answer(nil, fix) }
        // In a tunnel the position is poor or old. The car stays where it was seen last until it is seen again.
        guard fix.accuracy <= config.worstAccuracy else { return answer(nil, fix) }
        driven += moved

        let limit = min(path.length, stopLimit)
        var match = find(fix, expected: min(position + moved, limit), from: position - config.backwards, to: min(position + config.reach + moved * 1.5, limit))
        judge(&match, fix, limit: limit)
        if let match, !isOffRoute {
            // Small steps backwards would make distances flicker.
            if match.along > position || position - match.along > config.jitter { position = match.along }
        }
        progress.append((fix.time, driven, position))
        progress.removeAll { fix.time - $0.time > 4 }
        var result = answer(match, fix)
        result.stopsReached = reachStops(fix)
        if stops.count - nextStop <= 1, path.length - position <= config.arrivalDistance, !isOffRoute {
            hasArrived = true
            // "Du är framme" can be meant for the last few meters, which nobody drives.
            if let number = steps[result.stepIndex].announcements.indices.last, result.announcement == nil,
               spoken.map({ $0.step < result.stepIndex || $0.number < number }) ?? true {
                result.announcement = steps[result.stepIndex].announcements[number].text
            }
        }
        result.hasArrived = hasArrived
        return result
    }

    /// A stop must not be skipped only because the road passes it again on the way out.
    private var stopLimit: Double {
        guard nextStop < stops.count - 1 else { return path.length }
        return min(stops[nextStop] + 2 * config.stopDistance, path.length)
    }

    // MARK: Where the car is

    private func find(_ fix: Fix, expected: Double, from start: Double, to end: Double, course tolerance: Double? = nil) -> Match? {
        let c = path.cumulative, here = fix.coordinate
        let kLat = Coordinate.metersPerDegree, kLon = kLat * cos(here.latitude * .pi / 180)
        var i = segment(at: start), best: Match?, lowest = Double.infinity
        while i < c.count - 1, c[i] <= end || best == nil {
            defer { i += 1 }
            guard c[i + 1] > c[i] else { continue }
            let a = path.coordinates[i], b = path.coordinates[i + 1]
            let ax = (a.longitude - here.longitude) * kLon, ay = (a.latitude - here.latitude) * kLat
            let dx = (b.longitude - a.longitude) * kLon, dy = (b.latitude - a.latitude) * kLat
            let t = min(1, max(0, -(ax * dx + ay * dy) / (dx * dx + dy * dy)))
            let offset = hypot(ax + t * dx, ay + t * dy), along = c[i] + t * (c[i + 1] - c[i])
            var course = atan2(dx, dy) * 180 / .pi
            if course < 0 { course += 360 }
            let turned = fix.speed >= config.movingSpeed ? fix.course.map { bearingDifference($0, course) } ?? 0 : 0
            if let tolerance, turned > tolerance { continue }
            // Where the route passes the same place twice, the direction tells which time it is, and otherwise what the car can have driven.
            let score = offset + 0.35 * turned + 0.04 * abs(along - expected)
            guard score < lowest else { continue }
            lowest = score
            best = Match(along: along, offset: offset, turned: turned,
                         coordinate: Coordinate(latitude: a.latitude + (b.latitude - a.latitude) * t, longitude: a.longitude + (b.longitude - a.longitude) * t),
                         course: course)
        }
        return best
    }

    private func segment(at distance: Double) -> Int {
        var low = 0, high = path.cumulative.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if path.cumulative[mid] <= distance { low = mid } else { high = mid }
        }
        return low
    }

    /// Decides if the car is on the route. Replaces the match when the car has come back to the route further on.
    private mutating func judge(_ match: inout Match?, _ fix: Fix, limit: Double) {
        guard let found = match else { return }
        let isMoving = fix.speed >= config.movingSpeed
        let onFerry = path.ferries.contains { $0.lowerBound - 30 <= position && position < $0.upperBound }
        // How much of what the car has driven lately was along the route. Nil until it has driven enough to tell.
        let gained: Double? = if let first = progress.first, driven - first.driven > 25 { (found.along - first.position) / (driven - first.driven) } else { nil }
        let followsRoad = isMoving && found.turned <= config.sameCourse && gained ?? 1 > 0.5
        var width = onFerry ? config.ferryWidth : max(followsRoad ? config.alongWidth : config.width, config.accuracyFactor * fix.accuracy)
        if let start = startOffset ?? (last == nil ? found.offset : nil) {
            width = max(width, start + config.width)
            startOffset = found.offset <= config.stallWidth ? nil : start
        }
        // Beside the road, driving, and getting nowhere along it: the car has gone straight on where the route turns.
        let isStalled = startOffset == nil && !onFerry && isMoving && found.offset > max(config.stallWidth, 1.5 * fix.accuracy) && gained ?? 1 < 0.3
        let isLost = found.offset > width || isStalled
        doubtSince = isLost ? doubtSince ?? fix.time : nil
        let isBackwards = isMoving && !onFerry && found.turned > config.wrongWay
        wrongWaySince = isBackwards ? wrongWaySince ?? fix.time : isMoving ? nil : wrongWaySince

        if isLost || isOffRoute,
           let later = find(fix, expected: position, from: position, to: limit, course: config.rejoinCourse), later.offset <= config.width * 0.6, isMoving {
            rejoinSince = rejoinSince ?? fix.time
            if fix.time - (rejoinSince ?? fix.time) >= config.rejoinPatience {
                match = later
                position = later.along
                doubtSince = nil; wrongWaySince = nil; rejoinSince = nil
                progress = []
            }
        } else {
            rejoinSince = nil
        }
        isOffRoute = doubtSince.map { fix.time - $0 >= config.patience } ?? false
            || wrongWaySince.map { fix.time - $0 >= config.wrongWayPatience } ?? false
    }

    // MARK: What to tell

    private mutating func answer(_ match: Match?, _ fix: Fix) -> Update {
        let index = steps.lastIndex { $0.end > $0.start && $0.start <= position } ?? 0
        let step = steps[index]
        let left = max(0, step.end - position), share = step.end > step.start ? min(1, left / (step.end - step.start)) : 0
        let isCertain = match != nil && doubtSince == nil && wrongWaySince == nil && (match?.offset ?? 0) <= (startOffset == nil ? .infinity : config.width)
        return Update(
            position: position, onRoad: isCertain ? match?.coordinate : nil, roadCourse: isCertain ? match?.course : nil, offset: match?.offset ?? 0,
            stepIndex: index, stepDistanceRemaining: left, stepDurationRemaining: step.duration * share,
            distanceRemaining: max(0, path.length - position),
            durationRemaining: step.duration * share + steps[(index + 1)...].reduce(0) { $0 + $1.duration },
            announcement: isCertain ? announcement(step: index, left: left, speed: fix.speed) : nil,
            isOffRoute: isOffRoute, hasArrived: hasArrived)
    }

    private mutating func announcement(step: Int, left: Double, speed: Double) -> String? {
        let texts = steps[step].announcements
        // When several are due, only the one nearest to the turn is still true.
        guard let number = texts.lastIndex(where: { left <= $0.distance + 1 }) else { return nil }
        if let spoken, spoken.step > step || spoken.step == step && spoken.number >= number { return nil }
        spoken = (step, number)
        // It names a distance. Too late, as after coming back to the route, that would be wrong.
        return texts[number].distance - left <= max(40, speed * 3) ? texts[number].text : nil
    }

    private mutating func reachStops(_ fix: Fix) -> Int {
        var count = 0
        while nextStop < stops.count - 1 {
            let stop = stops[nextStop], place = path.coordinate(at: stop)
            let isClose = fix.coordinate.distance(to: place) <= config.stopDistance
            if isClose, fix.speed < 0.8 { stoodSince = stoodSince ?? fix.time } else { stoodSince = nil }
            guard position >= stop || stoodSince.map({ fix.time - $0 >= config.stopStandstill }) ?? false else { break }
            stoodSince = nil
            nextStop += 1
            count += 1
        }
        return count
    }
}
