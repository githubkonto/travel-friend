import Foundation

/// Every value that shapes when and what the app suggests. Tune here after test drives.
public struct SuggestionConfig: Sendable, Equatable {
    // Ranking
    /// Lists get shorter rather than being filled with weaker places than this.
    public var minimumListScore = 0.4
    /// Places closer than this to the start are not part of the trip.
    public var skippedAtStart: Double = 3_000
    public var maximumDetour: TimeInterval = 20 * 60
    public var detourWeight = 0.45
    /// Score lost for each already chosen place of the same kind.
    public var sameKindPenalty = 0.12
    public var sameCategoryPenalty = 0.04
    /// Places closer together than this along the route compete with each other.
    public var crowdingDistance: Double = 8_000
    public var crowdingPenalty = 0.15

    // Live timing
    public var minimumLiveScore = 0.4
    /// Shorter than before a trip: changing plans on the road should be easy.
    public var maximumLiveDetour: TimeInterval = 10 * 60
    public var earliestNotice: TimeInterval = 5 * 60
    public var latestNotice: TimeInterval = 3 * 60
    public var displayDuration: TimeInterval = 20
    public var turnMargin: TimeInterval = 20
    public var minimumInterval: TimeInterval = 3 * 60

    // Road information
    /// Points further than this from the route belong to another road.
    public var roadPointWidth: Double = 60
    public var roadLineWidth: Double = 45
    /// How much of the route an event must share, unless half of the event is shorter.
    public var roadLineOverlap: Double = 1_000
    /// At or below this the road may be slippery, in degrees Celsius.
    public var coldRoad = 1.0
    /// Measurements further from the car than this say little about the road here.
    public var weatherReach: Double = 25_000
    public var incidentNotice: TimeInterval = 10 * 60
    /// A closed road needs time to choose another way.
    public var closedRoadNotice: TimeInterval = 30 * 60
    public var slipperyNotice: TimeInterval = 5 * 60
    public var slipperyRepeat: TimeInterval = 45 * 60
    public var cameraEarliest: TimeInterval = 5 * 60
    public var cameraLatest: TimeInterval = 60
    public var cameraInterval: TimeInterval = 6 * 60
    /// A picture older than this may show another road than the one ahead.
    public var cameraMaximumAge: TimeInterval = 30 * 60
    public var roadNoticeDuration: TimeInterval = 15
    public var speedCameraNotice: TimeInterval = 25
    public var speedCameraMinimumDistance: Double = 500

    public init() {}
}
