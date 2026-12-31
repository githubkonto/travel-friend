import Foundation

/// Rough detour time from straight-line distance, until the router gives a real answer.
public func estimatedDetour(offset: Double) -> TimeInterval {
    let roadFactor = 1.35, metersPerSecond = 50 / 3.6
    return 2 * offset * roadFactor / metersPerSecond
}

private extension PlaceCandidate {
    /// Food, museums and the like are only worth a stop when they are open on arrival.
    func withOpening(now: Date) -> PlaceCandidate {
        let config = SuggestionConfig()
        let isFood = place.category == .food
        guard isFood || config.kindsThatClose.contains(place.kind) else { return self }
        var candidate = self
        let arrival = now.addingTimeInterval(timeAhead + detour / 2)
        if let hours = place.openingHours { candidate.opening = OpeningHours(hours).state(at: arrival, margin: config.minimumOpenTime) }
        let likely = isFood ? config.unknownOpeningHours : config.unknownVisitingHours
        candidate.isProbablyClosed = candidate.opening == .unknown && !likely.contains(Calendar.current.component(.hour, from: arrival))
        return candidate
    }
}

/// Places along a planned route.
public struct CorridorSearch: Sendable {
    private let store: PlaceStore
    public init(store: PlaceStore) { self.store = store }

    /// - Parameters:
    ///   - from: Meters already driven. Only places ahead of this are returned.
    ///   - lookahead: How far ahead to search, or nil for the rest of the route.
    ///   - width: Largest straight-line distance from the route, in meters.
    public func candidates(along route: RoutePath, from: Double = 0, lookahead: Double? = nil, width: Double = 10_000,
                           minimumScore: Double = 0,
                           categories: Set<PlaceCategory> = Set(PlaceCategory.allCases), fastFood: Bool = false,
                           now: Date = .now) throws -> [PlaceCandidate] {
        let end = lookahead.map { from + $0 } ?? .infinity
        let speed = route.duration > 0 ? route.length / route.duration : 80 / 3.6
        var best: [Int64: (place: Place, projection: RoutePath.Projection)] = [:]

        for chunk in route.chunks {
            // Trim to the part of the chunk that is still ahead.
            var segments = chunk.segments
            while let first = segments.first, route.cumulative[first + 1] <= from { segments.removeFirst() }
            while let last = segments.last, route.cumulative[last] > end { segments.removeLast() }
            guard !segments.isEmpty else { continue }

            let box = BoundingBox(containing: route.coordinates[segments.lowerBound...segments.upperBound], margin: width)
            for place in try store.places(in: box, minimumScore: minimumScore, categories: categories, fastFood: fastFood) {
                let projection = route.project(place.coordinate, segments: segments)
                guard projection.offset <= width, projection.distanceAlong >= from, projection.distanceAlong <= end else { continue }
                if let known = best[place.id], known.projection.offset <= projection.offset { continue }
                best[place.id] = (place, projection)
            }
        }
        return best.values.map { place, projection in
            let ahead = projection.distanceAlong - from
            return PlaceCandidate(place: place, distanceAhead: ahead, offset: projection.offset,
                                  timeAhead: ahead / speed, detour: estimatedDetour(offset: projection.offset)).withOpening(now: now)
        }
        .sorted { ($0.distanceAhead, $0.id) < ($1.distanceAhead, $1.id) }
    }
}

/// Places ahead of the car when there is no planned route.
public struct AheadSearch: Sendable {
    private let store: PlaceStore
    public init(store: PlaceStore) { self.store = store }

    /// - Parameter speed: Meters per second. Decides how far ahead to look.
    public func candidates(from position: Coordinate, course: Double, speed: Double, halfAngle: Double = 40,
                           minimumScore: Double = 0,
                           categories: Set<PlaceCategory> = Set(PlaceCategory.allCases), fastFood: Bool = false,
                           now: Date = .now) throws -> [PlaceCandidate] {
        let effectiveSpeed = max(speed, 30 / 3.6)
        let radius = min(max(effectiveSpeed * 8 * 60, 5_000), 20_000)
        return try store.places(in: BoundingBox(around: position, radius: radius), minimumScore: minimumScore, categories: categories, fastFood: fastFood)
            .compactMap { place -> PlaceCandidate? in
                let distance = position.distance(to: place.coordinate)
                let angle = bearingDifference(course, position.bearing(to: place.coordinate))
                guard distance <= radius, angle <= halfAngle else { return nil }
                let ahead = distance * cos(angle * .pi / 180)
                let offset = distance * sin(angle * .pi / 180)
                return PlaceCandidate(place: place, distanceAhead: ahead, offset: offset,
                                      timeAhead: ahead / effectiveSpeed, detour: estimatedDetour(offset: offset)).withOpening(now: now)
            }
            .sorted { ($0.distanceAhead, $0.id) < ($1.distanceAhead, $1.id) }
    }
}
