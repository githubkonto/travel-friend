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

    public init() {}
}
