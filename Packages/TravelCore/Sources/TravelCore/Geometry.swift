import Foundation

public struct Coordinate: Hashable, Sendable, Codable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    static let metersPerDegree = 111_195.0

    /// Great-circle distance in meters.
    public func distance(to other: Coordinate) -> Double {
        let lat1 = latitude * .pi / 180, lat2 = other.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (other.longitude - longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * 6_371_000 * asin(min(1, sqrt(a)))
    }

    /// Initial bearing in degrees, 0..<360, clockwise from north.
    public func bearing(to other: Coordinate) -> Double {
        let lat1 = latitude * .pi / 180, lat2 = other.latitude * .pi / 180
        let dLon = (other.longitude - longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let degrees = atan2(y, x) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }
}

public struct BoundingBox: Hashable, Sendable {
    public var minLatitude, maxLatitude, minLongitude, maxLongitude: Double

    public init(around center: Coordinate, radius: Double) {
        self.init(containing: [center], margin: radius)
    }

    /// `coordinates` must not be empty.
    public init(containing coordinates: some Collection<Coordinate>, margin: Double) {
        precondition(!coordinates.isEmpty)
        var minLat = Double.infinity, maxLat = -Double.infinity
        var minLon = Double.infinity, maxLon = -Double.infinity
        for c in coordinates {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude); maxLon = max(maxLon, c.longitude)
        }
        let dLat = margin / Coordinate.metersPerDegree
        // Longitude degrees shrink towards the pole, so use the northernmost edge.
        let widest = min(89, max(abs(minLat - dLat), abs(maxLat + dLat)))
        let dLon = dLat / cos(widest * .pi / 180)
        minLatitude = minLat - dLat; maxLatitude = maxLat + dLat
        minLongitude = minLon - dLon; maxLongitude = maxLon + dLon
    }

    public func contains(_ c: Coordinate) -> Bool {
        c.latitude >= minLatitude && c.latitude <= maxLatitude
            && c.longitude >= minLongitude && c.longitude <= maxLongitude
    }
}

/// Smallest difference between two bearings, 0...180.
public func bearingDifference(_ a: Double, _ b: Double) -> Double {
    let d = abs(a - b).truncatingRemainder(dividingBy: 360)
    return d > 180 ? 360 - d : d
}
