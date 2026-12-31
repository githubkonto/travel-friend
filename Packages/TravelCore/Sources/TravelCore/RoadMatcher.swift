import Foundation

/// Something on the road, placed by its distance in meters from the start of the path.
public struct OnRoad<Item: Identifiable & Sendable & Hashable>: Identifiable, Hashable, Sendable where Item.ID: Sendable {
    public var item: Item
    public var start: Double
    public var end: Double
    /// 0 the first time the path passes the item, 1 the second time and so on.
    public var pass: Int

    public struct Key: Hashable, Sendable { var item: Item.ID; var pass: Int }
    public var id: Key { Key(item: item.id, pass: pass) }
}

/// What is known about the roads along a path, in driving order.
public struct RoadOverview: Sendable {
    public var weather: [OnRoad<RoadWeather>] = []
    public var incidents: [OnRoad<RoadIncident>] = []
    public var stretches: [OnRoad<RoadStretch>] = []
    public var cameras: [OnRoad<RoadCamera>] = []
    public var speedCameras: [OnRoad<SpeedCamera>] = []
    public var warnings: [OnRoad<WeatherWarning>] = []
    public var restAreas: [OnRoad<RestArea>] = []
    public var chargers: [OnRoad<Charger>] = []
    /// Where the route takes a ferry.
    public var ferries: [OnRoad<FerryPassage>] = []
    /// What the weather station at a camera measures. Missing for cameras without a station of their own.
    public var conditions: [OnRoad<RoadCamera>.ID: RoadConditions] = [:]
    public init() {}

    public var coldest: OnRoad<RoadWeather>? {
        weather.filter { $0.item.roadTemperature != nil }.min { $0.item.roadTemperature! < $1.item.roadTemperature! }
    }
    public var worstStretch: OnRoad<RoadStretch>? { stretches.max { ($0.item.code, $1.start) < ($1.item.code, $0.start) } }

    /// Whether a picture of the road at this camera is of extra value: cold, snow, difficult conditions or something in the way.
    public func needsPicture(_ camera: OnRoad<RoadCamera>, config: SuggestionConfig) -> Bool {
        let near = weather.min { abs($0.start - camera.start) < abs($1.start - camera.start) }
        if let near, abs(near.start - camera.start) < config.weatherReach, near.item.isWintry(below: config.coldRoad) { return true }
        if stretches.contains(where: { $0.item.isSlippery && $0.start <= camera.start && $0.end >= camera.start }) { return true }
        return incidents.contains { $0.item.isSerious && $0.start - 3_000 <= camera.start && $0.end + 3_000 >= camera.start }
    }
}

/// A ferry on the route, with its departures when Trafikverket runs it.
public struct FerryPassage: Identifiable, Hashable, Sendable {
    /// 0 for the first ferry on the route.
    public var id: Int
    public var ferry: Ferry?
    /// Towards the other side, in order of time.
    public var departures: [FerryDeparture] = []

    /// The ones the car can catch when it is there at `arrival`.
    public func departures(after arrival: Date, config: SuggestionConfig = .init()) -> [FerryDeparture] {
        departures.filter { $0.leaves >= arrival.addingTimeInterval(config.ferryMargin) }
    }
}

extension RoadIncident {
    /// Worth interrupting the driver for. The rest is only listed.
    public var isSerious: Bool {
        switch kind {
        case .accident, .closed, .animals: true
        case .vehicle, .obstacle: severity >= 4
        case .damage, .roadwork, .restriction: severity >= 5
        }
    }
}

/// Finds which of the country's road information belongs to a path.
public struct RoadMatcher: Sendable {
    private struct Cell: Hashable { var x, y: Int32 }

    public let path: RoutePath
    private let config: SuggestionConfig
    private let box: BoundingBox
    private let cells: [Cell: [Int32]]
    private let cellLatitude: Double, cellLongitude: Double

    public init(path: RoutePath, config: SuggestionConfig = .init()) {
        self.path = path
        self.config = config
        let width = max(config.roadPointWidth, config.roadLineWidth)
        box = BoundingBox(containing: path.coordinates, margin: width)
        let kLat = 1_000 / Coordinate.metersPerDegree
        let kLon = kLat / cos(path.coordinates[0].latitude * .pi / 180)
        var cells: [Cell: [Int32]] = [:]
        for i in 0..<(path.coordinates.count - 1) {
            let b = BoundingBox(containing: path.coordinates[i...(i + 1)], margin: width)
            for y in Int32(b.minLatitude / kLat)...Int32(b.maxLatitude / kLat) {
                for x in Int32(b.minLongitude / kLon)...Int32(b.maxLongitude / kLon) { cells[Cell(x: x, y: y), default: []].append(Int32(i)) }
            }
        }
        self.cells = cells
        cellLatitude = kLat; cellLongitude = kLon
    }

    public func overview(of info: RoadInfo, at date: Date) -> RoadOverview {
        var result = RoadOverview()
        result.weather = place(info.weather.filter { $0.isCurrent(on: date) }) { points($0.coordinate) }
        result.cameras = onePerSpot(place(info.cameras.filter { date.timeIntervalSince($0.takenAt) < config.cameraMaximumAge }) { points($0.coordinate) })
        let stations = Dictionary(info.weather.filter { $0.isCurrent(on: date) }.map { ($0.id, $0) }) { a, _ in a }
        for camera in result.cameras {
            guard let weather = camera.item.stationID.flatMap({ stations[$0] }) else { continue }
            result.conditions[camera.id] = RoadConditions(weather: weather, heading: heading(at: camera.start), config: config)
        }
        result.speedCameras = place(info.speedCameras) { camera in
            // The camera looks at oncoming cars, so it measures those driving the opposite way.
            points(camera.coordinate).filter { bearingDifference(heading(at: $0.lowerBound), camera.bearing + 180) <= 60 }
        }
        result.incidents = place(info.incidents.filter { $0.isActive(at: date) }) { incident in
            if incident.line.count == 1 { return points(incident.line[0], width: config.roadLineWidth) }
            return overlaps(incident.line, sameDirection: incident.affectsOneDirection, atLeast: config.roadLineOverlap)
        }
        result.stretches = place(info.stretches.filter { $0.line.count > 1 }) { overlaps($0.line, sameDirection: false, atLeast: config.roadLineOverlap) }
        result.warnings = place(info.warnings.filter { ($0.end ?? .distantFuture) > date && $0.start < date.addingTimeInterval(path.duration) }, inside)
        result.restAreas = beside(info.restAreas, width: config.restAreaWidth, at: \.coordinate).map { area in
            var area = area
            area.item.isAcross = isAcross(area)
            return area
        }
        result.chargers = beside(info.chargers, width: config.chargerWidth, at: \.coordinate)
        result.ferries = path.ferries.enumerated().map { index, range in
            let middle = path.coordinate(at: (range.lowerBound + range.upperBound) / 2)
            let ferry = info.ferries.filter { $0.coordinate.distance(to: middle) <= config.ferryWidth }
                .min { $0.coordinate.distance(to: middle) < $1.coordinate.distance(to: middle) }
            let from = path.coordinate(at: range.lowerBound), to = path.coordinate(at: range.upperBound)
            let departures = info.departures.filter { $0.ferry == ferry?.id && info.leads($0, from: from, to: to) != false }
            return OnRoad(item: FerryPassage(id: index, ferry: ferry, departures: departures), start: range.lowerBound, end: range.upperBound, pass: 0)
        }
        return result
    }

    private func place<Item>(_ items: [Item], _ find: (Item) -> [ClosedRange<Double>]) -> [OnRoad<Item>] {
        items.flatMap { item in find(item).enumerated().map { OnRoad(item: item, start: $1.lowerBound, end: $1.upperBound, pass: $0) } }
            .sorted { $0.start < $1.start }
    }

    /// Several cameras often share a mast. The one looking the way the car drives shows the road ahead.
    private func onePerSpot(_ cameras: [OnRoad<RoadCamera>]) -> [OnRoad<RoadCamera>] {
        func turn(_ c: OnRoad<RoadCamera>) -> Double { c.item.direction.map { bearingDifference($0, heading(at: c.start)) } ?? 90 }
        return cameras.reduce(into: []) { result, camera in
            if let last = result.last, camera.start - last.start < 150 {
                if turn(camera) < turn(last) { result[result.count - 1] = camera }
            } else {
                result.append(camera)
            }
        }
    }

    /// Direction of travel, measured over a distance so small bends do not matter.
    private func heading(at distance: Double) -> Double {
        path.coordinate(at: distance - 40).bearing(to: path.coordinate(at: distance + 40))
    }

    /// The places where the path passes a point. A path can pass twice, for example out and back.
    private func points(_ point: Coordinate, width: Double? = nil) -> [ClosedRange<Double>] {
        passes(point, width: width ?? config.roadPointWidth).map { $0...$0 }
    }

    private func passes(_ point: Coordinate, width: Double) -> [Double] {
        guard box.contains(point),
              let segments = cells[Cell(x: Int32(point.longitude / cellLongitude), y: Int32(point.latitude / cellLatitude))] else { return [] }
        var result: [RoutePath.Projection] = []
        for segment in segments {
            let hit = path.project(point, segments: Int(segment)..<Int(segment) + 1)
            guard hit.offset <= width else { continue }
            if let last = result.last, hit.distanceAlong - last.distanceAlong < 500 {
                if hit.offset < last.offset { result[result.count - 1] = hit }
            } else {
                result.append(hit)
            }
        }
        return result.map(\.distanceAlong)
    }

    /// What lies beside the path, at the nearest point of it.
    private func beside<Item>(_ items: [Item], width: Double, at place: (Item) -> Coordinate) -> [OnRoad<Item>] {
        let area = BoundingBox(containing: path.coordinates, margin: width)
        return items.compactMap { item in
            let point = place(item)
            guard area.contains(point) else { return nil }
            let hit = path.project(point)
            return hit.offset <= width ? OnRoad(item: item, start: hit.distanceAlong, end: hit.distanceAlong, pass: 0) : nil
        }.sorted { $0.start < $1.start }
    }

    private func isAcross(_ area: OnRoad<RestArea>) -> Bool {
        guard let limit = path.speedLimit(at: area.start), limit >= config.dividedRoadLimit else { return false }
        let turn = (path.coordinate(at: area.start).bearing(to: area.item.coordinate) - heading(at: area.start) + 360).truncatingRemainder(dividingBy: 360)
        return turn >= 180
    }

    /// The parts of the path that follow a line, rather than cross it.
    private func overlaps(_ line: [Coordinate], sameDirection: Bool, atLeast minimum: Double) -> [ClosedRange<Double>] {
        var hits: [(along: Double, onLine: Double)] = []
        var travelled = 0.0
        let step = 100.0
        for i in line.indices {
            if i > 0 {
                let a = line[i - 1], b = line[i], length = a.distance(to: b)
                let parts = max(1, Int((length / step).rounded(.up)))
                for part in 1..<max(parts, 1) + 1 {
                    let t = Double(part) / Double(parts)
                    let point = Coordinate(latitude: a.latitude + (b.latitude - a.latitude) * t, longitude: a.longitude + (b.longitude - a.longitude) * t)
                    for along in passes(point, width: config.roadLineWidth) { hits.append((along, travelled + length * t)) }
                }
                travelled += length
            } else {
                for along in passes(line[0], width: config.roadLineWidth) { hits.append((along, 0)) }
            }
        }
        hits.sort { $0.along < $1.along }
        var result: [ClosedRange<Double>] = []
        var first = 0
        for i in hits.indices where i == hits.count - 1 || hits[i + 1].along - hits[i].along > 600 {
            let group = hits[first...i]
            first = i + 1
            guard let from = group.first, let to = group.last else { continue }
            // Starting or ending the trip in the middle of the event leaves only a part of it.
            let isAtEdge = from.along < 100 || to.along > path.length - 100
            guard to.along - from.along >= min(travelled / 2, isAtEdge ? 100 : minimum), !(sameDirection && to.onLine < from.onLine) else { continue }
            result.append(from.along...to.along)
        }
        return result
    }

    private func inside(_ warning: WeatherWarning) -> [ClosedRange<Double>] {
        let step = 2_000.0
        var start: Double?
        var result: [ClosedRange<Double>] = []
        for distance in stride(from: 0, through: path.length + step, by: step) {
            let isInside = distance <= path.length && warning.contains(path.coordinate(at: distance))
            if isInside { start = start ?? distance } else if let from = start { result.append(from...max(from, distance - step)); start = nil }
        }
        return result
    }
}

extension RoadInfo {
    /// Whether a departure goes from one shore to the other and not back. nil when the harbor is not known.
    func leads(_ departure: FerryDeparture, from: Coordinate, to: Coordinate) -> Bool? {
        func isAtStart(_ name: String) -> Bool? {
            var nearest = (distance: 8_000.0, isAtStart: Bool?.none)
            for harbor in harbors where harbor.name == name {
                let start = harbor.coordinate.distance(to: from), end = harbor.coordinate.distance(to: to)
                if min(start, end) < nearest.distance { nearest = (min(start, end), start < end) }
            }
            return nearest.isAtStart
        }
        return isAtStart(departure.from) ?? isAtStart(departure.to).map { !$0 }
    }

    /// Without a destination there is no route to look along. The road the car is on, followed ahead, takes its place.
    /// - Returns: A short line straight ahead when the car is on a small road that Trafikverket does not describe.
    public func roadAhead(of position: Coordinate, course: Double, speed: Double, reach: Double = 60_000, config: SuggestionConfig = .init()) -> RoutePath? {
        var best: (offset: Double, path: RoutePath, along: Double)?
        for stretch in stretches where stretch.line.count > 1 {
            let box = BoundingBox(containing: stretch.line, margin: config.roadLineWidth)
            guard box.contains(position), let path = RoutePath(coordinates: stretch.line, duration: 1) else { continue }
            let hit = path.project(position)
            guard hit.offset <= config.roadLineWidth, hit.offset < best?.offset ?? .infinity else { continue }
            let direction = path.coordinate(at: hit.distanceAlong - 40).bearing(to: path.coordinate(at: hit.distanceAlong + 40))
            if bearingDifference(direction, course) <= 40 {
                best = (hit.offset, path, hit.distanceAlong)
            } else if bearingDifference(direction, course + 180) <= 40, let back = RoutePath(coordinates: stretch.line.reversed(), duration: 1) {
                best = (hit.offset, back, back.length - hit.distanceAlong)
            }
        }
        guard let best else {
            let radians = course * .pi / 180, reach = 1_500 / Coordinate.metersPerDegree
            let end = Coordinate(latitude: position.latitude + reach * cos(radians),
                                 longitude: position.longitude + reach * sin(radians) / cos(position.latitude * .pi / 180))
            return RoutePath(coordinates: [position, end], duration: 1_500 / max(speed, 14))
        }
        var line = [best.path.coordinate(at: best.along)]
        line += zip(best.path.coordinates, best.path.cumulative).filter { $0.1 > best.along }.map(\.0)
        var length = best.path.length - best.along
        while length < reach, line.count > 1, let end = line.last {
            let heading = line[line.count - 2].bearing(to: end)
            let next = stretches.compactMap { stretch -> (turn: Double, line: [Coordinate])? in
                guard let a = stretch.line.first, let b = stretch.line.last, stretch.line.count > 1 else { return nil }
                let forward = a.distance(to: end) < 60 ? stretch.line : b.distance(to: end) < 60 ? stretch.line.reversed() : nil
                guard let forward else { return nil }
                let turn = bearingDifference(forward[0].bearing(to: forward[1]), heading)
                return turn <= 45 ? (turn, forward) : nil
            }.min { $0.turn < $1.turn }
            guard let next else { break }
            line += next.line.dropFirst()
            length += zip(next.line, next.line.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        }
        return RoutePath(coordinates: line, duration: length / max(speed, 14))
    }
}
