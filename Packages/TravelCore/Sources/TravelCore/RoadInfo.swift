import Foundation

/// What Trafikverket's roadside stations measured most recently.
public struct RoadWeather: Identifiable, Hashable, Sendable, Codable {
    public enum Precipitation: String, Sendable, Codable { case rain, freezingRain = "freezing_rain", snow, sleet }

    public var id: String
    public var name: String
    public var coordinate: Coordinate
    public var measuredAt: Date
    /// Degrees Celsius.
    public var roadTemperature: Double?
    public var airTemperature: Double?
    public var hasIce = false
    public var hasSnow = false
    public var precipitation: Precipitation?
    /// Meters per second, over the last ten minutes.
    public var wind: Double?
    public var gust: Double?
    /// Compass direction the wind comes from.
    public var windDirection: Double?
    /// Meters.
    public var visibility: Double?
    /// Percent.
    public var humidity: Double?
    public var dewpoint: Double?

    public var isSnowing: Bool { precipitation == .snow || precipitation == .sleet }

    /// Cold or white enough that the road may be slippery.
    public func isWintry(below limit: Double) -> Bool {
        hasIce || hasSnow || isSnowing || precipitation == .freezingRain || (roadTemperature ?? .infinity) <= limit
    }
}

public struct RoadIncident: Identifiable, Hashable, Sendable, Codable {
    public enum Kind: String, Sendable, Codable { case accident, closed, animals, vehicle, obstacle, damage, roadwork, restriction }

    public var id: String
    public var kind: Kind
    /// Trafikverket's scale: 1 none, 2 small, 4 large, 5 very large. 0 when not stated.
    public var severity: Int
    public var title: String
    public var message: String?
    public var road: String?
    public var location: String?
    public var start: Date
    public var end: Date?
    /// When only one direction is affected, the line runs in that direction.
    public var affectsOneDirection: Bool
    /// At least one point.
    public var line: [Coordinate]

    public func isActive(at date: Date) -> Bool { start <= date && (end ?? .distantFuture) > date }
}

/// Road conditions for a stretch of road.
public struct RoadStretch: Identifiable, Hashable, Sendable, Codable {
    public var id: String
    /// 1 normal, 2 difficult, 3 very difficult, 4 ice and snow.
    public var code: Int
    public var title: String
    public var surface: [String]
    public var warnings: [String]
    public var location: String?
    public var line: [Coordinate] = []

    public var isSlippery: Bool { code >= 3 || (code == 2 && !warnings.isEmpty) }
}

public struct RoadCamera: Identifiable, Hashable, Sendable, Codable {
    public var id: String
    public var name: String
    public var coordinate: Coordinate
    /// Compass direction the camera looks in, when known.
    public var direction: Double?
    /// Cameras at the same spot share a group.
    public var group: String?
    public var takenAt: Date
    public var picture: URL
    public var thumbnail: URL?
    public var fullSize: URL?

    /// The weather station the camera stands at, if any.
    public var stationID: String? {
        guard let group, group.hasPrefix("SE_STA_VVIS") else { return nil }
        return String(group.dropFirst("SE_STA_VVIS".count))
    }
}

public struct SpeedCamera: Identifiable, Hashable, Sendable, Codable {
    public var id: String
    public var coordinate: Coordinate
    /// Compass direction the camera looks in, which is towards the cars it measures.
    public var bearing: Double
}

/// A rest area with toilets and tables, kept by Trafikverket.
public struct RestArea: Identifiable, Hashable, Sendable, Codable {
    public enum Facility: String, Sendable, Codable, CaseIterable { case toilet, picnicFacilities, playground, dumpingStation }

    public var id: String
    public var name: String
    public var coordinate: Coordinate
    public var isOpen: Bool
    /// Some of it is out of order.
    public var isLimited = false
    public var facilities: Set<Facility>
    public var description: String?
    /// To the left of a road with separated directions. Many of those can only be reached from the other direction, but not all.
    public var isAcross = false
}

/// A road ferry run by Trafikverket.
public struct Ferry: Identifiable, Hashable, Sendable, Codable {
    public var id: Int
    public var name: String
    /// The middle of the crossing.
    public var coordinate: Coordinate
}

public struct FerryDeparture: Identifiable, Hashable, Sendable, Codable {
    public var id: Int
    public var ferry: Int
    public var leaves: Date
    public var from: String
    public var to: String
    /// Has to be called for in advance.
    public var isOnRequest: Bool
}

/// A warning from SMHI for an area.
public struct WeatherWarning: Identifiable, Hashable, Sendable, Codable {
    public enum Level: Int, Sendable, Codable, Comparable {
        case yellow = 1, orange, red
        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    public var id: Int
    public var level: Level
    public var title: String
    public var area: String
    public var message: String?
    public var start: Date
    public var end: Date?
    /// Outer rings only.
    public var rings: [[Coordinate]]

    public func contains(_ point: Coordinate) -> Bool {
        rings.contains { ring in
            var inside = false
            var previous = ring.count - 1
            for i in ring.indices {
                let a = ring[i], b = ring[previous]
                if (a.latitude > point.latitude) != (b.latitude > point.latitude),
                   point.longitude < (b.longitude - a.longitude) * (point.latitude - a.latitude) / (b.latitude - a.latitude) + a.longitude {
                    inside.toggle()
                }
                previous = i
            }
            return inside
        }
    }
}

/// Everything known about the roads right now, for the whole country.
public struct RoadInfo: Sendable {
    public var weather: [RoadWeather] = []
    public var incidents: [RoadIncident] = []
    public var stretches: [RoadStretch] = []
    public var cameras: [RoadCamera] = []
    public var speedCameras: [SpeedCamera] = []
    public var warnings: [WeatherWarning] = []
    public var restAreas: [RestArea] = []
    public var ferries: [Ferry] = []
    /// In order of time.
    public var departures: [FerryDeparture] = []
    /// Comes with the app, not from a feed.
    public var chargers: [Charger] = []
    /// Where the ferries leave from, by name. Trafikverket only gives the names, so the positions come with the app.
    public var harbors: [Harbor] = []
    /// Where the stretches run, by their id.
    private var lines: [String: [Coordinate]] = [:]
    public init() {}

    /// Some stretches have no known line, so their lines should be fetched again.
    public var lacksLines: Bool { stretches.contains { $0.line.isEmpty } }

    /// Replaces one kind of information. Throws, and changes nothing, when the answer cannot be read.
    public mutating func read(_ data: Data, from feed: RoadFeed) throws {
        switch feed {
        case .weather: weather = try RoadFeed.readWeather(data)
        case .incidents: incidents = try RoadFeed.readIncidents(data)
        case .conditions: stretches = try RoadFeed.readConditions(data)
        case .stretchLines: lines = try RoadFeed.readStretchLines(data)
        case .cameras: cameras = try RoadFeed.readCameras(data)
        case .speedCameras: speedCameras = try RoadFeed.readSpeedCameras(data)
        case .warnings: warnings = try RoadFeed.readWarnings(data)
        case .restAreas: restAreas = try RoadFeed.readRestAreas(data)
        case .ferries: ferries = try RoadFeed.readFerries(data)
        case .departures: departures = try RoadFeed.readDepartures(data)
        }
        if feed == .conditions || feed == .stretchLines {
            for i in stretches.indices { stretches[i].line = lines[stretches[i].id] ?? [] }
        }
    }

    public mutating func remove(_ feed: RoadFeed) {
        switch feed {
        case .weather: weather = []
        case .incidents: incidents = []
        case .conditions: stretches = []
        case .stretchLines: lines = [:]
        case .cameras: cameras = []
        case .speedCameras: speedCameras = []
        case .warnings: warnings = []
        case .restAreas: restAreas = []
        case .ferries: ferries = []
        case .departures: departures = []
        }
    }
}
