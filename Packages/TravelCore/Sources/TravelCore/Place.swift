import Foundation

public enum PlaceCategory: String, CaseIterable, Sendable, Codable, Identifiable {
    case culture, nature, food, family
    public var id: String { rawValue }
}

public struct Place: Identifiable, Hashable, Sendable {
    public var id: Int64
    public var name: String
    public var category: PlaceCategory
    /// Finer type, such as "castle" or "viewpoint". Translated by the app.
    public var kind: String
    public var coordinate: Coordinate
    /// 0...1, set when the database is built. Not a user rating.
    public var score: Double
    public var summary: String?
    public var imageFile: String?
    public var imageAuthor: String?
    public var imageLicense: String?
    public var wikipediaTitle: String?
    public var website: String?
    public var openingHours: String?

    public init(id: Int64, name: String, category: PlaceCategory, kind: String, coordinate: Coordinate,
                score: Double, summary: String? = nil, imageFile: String? = nil, imageAuthor: String? = nil,
                imageLicense: String? = nil, wikipediaTitle: String? = nil, website: String? = nil,
                openingHours: String? = nil) {
        self.id = id; self.name = name; self.category = category; self.kind = kind
        self.coordinate = coordinate; self.score = score; self.summary = summary
        self.imageFile = imageFile; self.imageAuthor = imageAuthor; self.imageLicense = imageLicense
        self.wikipediaTitle = wikipediaTitle; self.website = website; self.openingHours = openingHours
    }
}

/// A place in relation to where the driver is going.
public struct PlaceCandidate: Identifiable, Hashable, Sendable {
    public var place: Place
    /// Meters from the driver (or the start) to where they would turn off.
    public var distanceAhead: Double
    /// Straight-line meters from the route or the driver's heading.
    public var offset: Double
    /// Seconds from now until the turn-off, when it can be estimated.
    public var timeAhead: TimeInterval
    public var detour: TimeInterval
    /// False until the routing service has confirmed the detour. Show "ca".
    public var detourIsExact: Bool

    public var id: Int64 { place.id }

    public init(place: Place, distanceAhead: Double, offset: Double, timeAhead: TimeInterval,
                detour: TimeInterval, detourIsExact: Bool = false) {
        self.place = place; self.distanceAhead = distanceAhead; self.offset = offset
        self.timeAhead = timeAhead; self.detour = detour; self.detourIsExact = detourIsExact
    }
}
