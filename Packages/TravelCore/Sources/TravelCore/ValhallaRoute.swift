import Foundation

/// A route from a service that runs Valhalla, such as Stadia Maps: how to ask for it and how to read the answer.
public struct ValhallaRoute: Sendable {
    public struct Step: Hashable, Sendable {
        /// The same words as in `GuidanceStep`, such as "turn" and "slight left".
        public var maneuver: String
        public var modifier: String?
        public var names: [String]
        /// Road numbers, such as "E 4" and "55".
        public var codes: [String]
        /// Places on the signs, without the road numbers.
        public var destinations: [String]
        /// The number on the sign of a motorway exit.
        public var exitNumber: String?
        /// Which way out of a roundabout.
        public var roundaboutExit: Int?
        public var isFerry: Bool
        public var distance: Double
        public var duration: TimeInterval
        public var announcements: [Announcement]
        /// Where the step begins, in meters along the path.
        public var start = 0.0
        /// How many pieces of the path the step has, when the answer tells.
        var segments: Int?
    }

    public struct Announcement: Hashable, Sendable {
        /// Meters before the end of the step when the text is to be read.
        public var distance: Double
        public var text: String
    }

    /// The way to one stop.
    public struct Leg: Hashable, Sendable {
        /// The roads that describe it, in the form `RoadText.route` takes.
        public var roads: String
        public var steps: [Step]
    }

    public var path: RoutePath
    public var distance: Double
    public var duration: TimeInterval
    public var legs: [Leg]
}

public enum ValhallaError: Error, Hashable {
    case noRoute
    /// Ask again later: the limit of the account or the service is reached.
    case tooManyRequests
    case badKey
    /// The service said no for another reason, by its own code.
    case refused(String)
    case unreadable
}

// MARK: Asking

extension ValhallaRoute {
    /// - Parameters:
    ///   - course: The way a moving car is going, so that it is not asked to turn around.
    ///   - alternatives: How many other routes to ask for. The service only gives them to a single stop.
    public static func request(from origin: Coordinate, to stops: [Coordinate], course: Double? = nil, alternatives: Int = 0,
                               key: String) throws -> URLRequest {
        var locations = [Query.Location(origin)]
        if let course, course.isFinite, course >= 0 {
            locations[0].heading = Int(course.rounded()) % 360
            locations[0].heading_tolerance = 60
        }
        locations += stops.map { Query.Location($0) }
        var url = URLComponents(string: "https://api-eu.stadiamaps.com/route/v1")!
        url.queryItems = [URLQueryItem(name: "api_key", value: key)]
        var request = URLRequest(url: url.url!, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Query(locations: locations, alternates: stops.count == 1 && alternatives > 0 ? alternatives : nil))
        return request
    }

    private struct Query: Encodable {
        struct Location: Encodable {
            var lat, lon: Double
            var type = "break"
            var heading, heading_tolerance: Int?

            init(_ c: Coordinate) { lat = c.latitude; lon = c.longitude }
        }

        struct Filters: Encodable {
            var action = "include"
            var attributes = ["shape_attributes.speed_limit"]
        }

        var locations: [Location]
        var alternates: Int?
        // Without live traffic, which the terms of Stadia Maps do not allow for spoken guidance.
        var costing = "auto"
        var language = "sv-SE"
        var units = "km"
        var format = "osrm"
        var voice_instructions = true
        var filters = Filters()
    }
}

// MARK: Reading

extension ValhallaRoute {
    /// The best route first.
    public static func routes(from data: Data, status: Int = 200) throws(ValhallaError) -> [ValhallaRoute] {
        switch status {
        case 429: throw .tooManyRequests
        case 401, 403: throw .badKey
        default: break
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
            throw status == 200 ? .unreadable : .refused("HTTP \(status)")
        }
        guard status == 200, answer.code == "Ok" else {
            // 171 and 442 are what Valhalla itself calls "no road nearby" and "no way there".
            if ["NoRoute", "NoSegment"].contains(answer.code) || [171, 442].contains(answer.error_code) { throw .noRoute }
            throw .refused(answer.code ?? answer.error_code.map(String.init) ?? "HTTP \(status)")
        }
        let routes = (answer.routes ?? []).compactMap(ValhallaRoute.init)
        if routes.isEmpty { throw .noRoute }
        return routes
    }

    private init?(_ route: Answer.Route) {
        let limits = route.legs.flatMap { $0.annotation?.maxspeed ?? [] }.map(\.kilometersPerHour)
        guard let line = decodePolyline(route.geometry),
              var path = RoutePath(coordinates: line, duration: route.duration, speedLimits: limits) else { return nil }
        legs = route.legs.map { Leg(roads: $0.summary ?? "", steps: $0.steps.map(Step.init)) }
        path.markFerries(steps: legs.flatMap(\.steps).map { ($0.distance, $0.isFerry) })
        Self.placeSteps(of: &legs, on: path)
        self.path = path
        distance = route.distance
        duration = route.duration
    }

    /// The steps are pieces of the path, so their places are exact. Without them the distances are fitted to the length of the path.
    private static func placeSteps(of legs: inout [Leg], on path: RoutePath) {
        let steps = legs.flatMap(\.steps), segments = steps.compactMap(\.segments)
        let isExact = segments.count == steps.count && segments.reduce(0, +) == path.coordinates.count - 1
        let total = steps.reduce(0) { $0 + $1.distance }, scale = total > 0 ? path.length / total : 1
        var point = 0, position = 0.0
        for leg in legs.indices {
            for step in legs[leg].steps.indices {
                legs[leg].steps[step].start = isExact ? path.cumulative[point] : min(position, path.length)
                point += legs[leg].steps[step].segments ?? 0
                position += legs[leg].steps[step].distance * scale
            }
        }
    }

    fileprivate struct Answer: Decodable {
        struct Route: Decodable {
            var distance, duration: Double
            var geometry: String
            var legs: [Leg]
        }

        struct Leg: Decodable {
            struct Annotation: Decodable { var maxspeed: [SpeedLimit]? }
            var summary: String?
            var steps: [Step]
            var annotation: Annotation?
        }

        /// Without a speed when the limit is unknown or there is none.
        struct SpeedLimit: Decodable {
            var speed: Double?
            var unit: String?

            var kilometersPerHour: Int? {
                guard let speed, speed > 0 else { return nil }
                return Int((unit == "mph" ? speed * 1.609344 : speed).rounded())
            }
        }

        struct Step: Decodable {
            struct Maneuver: Decodable {
                var type: String
                var modifier: String?
                var exit: Int?
            }

            struct Voice: Decodable {
                var distanceAlongGeometry: Double
                var announcement: String
            }

            var distance, duration: Double
            var mode: String
            var name, ref, destinations, exits: String?
            var maneuver: Maneuver
            var geometry: String?
            var voiceInstructions: [Voice]?
        }

        var code: String?
        var error_code: Int?
        var routes: [Route]?
    }
}

extension ValhallaRoute.Step {
    fileprivate init(_ step: ValhallaRoute.Answer.Step) {
        func list(_ text: String?, _ separator: String) -> [String] {
            (text ?? "").components(separatedBy: separator).map(RoadText.clean).filter { !$0.isEmpty }
        }
        // "E 4, E 18: Sundsvall, Kista" is road numbers and then places.
        let signs = (step.destinations ?? "").components(separatedBy: ": ")
        self.init(maneuver: step.maneuver.type, modifier: step.maneuver.modifier, names: list(step.name, ";"),
                  codes: list(step.ref, ";").filter(ValhallaText.isOnSigns), destinations: list(signs.last, ","),
                  exitNumber: list(step.exits, ";").first, roundaboutExit: step.maneuver.exit, isFerry: step.mode == "ferry",
                  distance: step.distance, duration: step.duration,
                  announcements: (step.voiceInstructions ?? []).map {
                      .init(distance: $0.distanceAlongGeometry, text: ValhallaText.spoken($0.announcement))
                  }.filter { !$0.text.isEmpty },
                  // The line of an arrival is the same point twice, which the path only has once.
                  segments: step.maneuver.type == "arrive" ? 0 : step.geometry.flatMap(decodePolyline).map { max(0, $0.count - 1) })
    }
}

/// Reads a line packed by Google's method with six decimals. Returns nil when the text is damaged.
func decodePolyline(_ text: String) -> [Coordinate]? {
    var numbers: [Int] = [], value = 0, shift = 0
    for byte in text.utf8 {
        guard (63...126).contains(byte), shift <= 30 else { return nil }
        value |= ((Int(byte) - 63) & 31) << shift
        shift += 5
        guard byte < 95 else { continue }
        numbers.append(value & 1 == 1 ? ~(value >> 1) : value >> 1)
        value = 0
        shift = 0
    }
    guard shift == 0, numbers.count.isMultiple(of: 2) else { return nil }
    var latitude = 0, longitude = 0
    return stride(from: 0, to: numbers.count, by: 2).map { i in
        latitude += numbers[i]
        longitude += numbers[i + 1]
        return Coordinate(latitude: Double(latitude) / 1e6, longitude: Double(longitude) / 1e6)
    }
}
