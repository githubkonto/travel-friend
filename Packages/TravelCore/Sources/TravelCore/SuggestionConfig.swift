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

    // Food
    /// Added to the score when a food place is open on arrival.
    public var openBonus = 0.25
    /// Added to the score of food right at the road. Falls to nothing at `foodReach`, in meters from the road.
    public var roadsideBonus = 0.12
    public var foodReach: Double = 2_000
    /// A place that closes sooner than this after arrival counts as closed.
    public var minimumOpenTime: TimeInterval = 30 * 60
    /// Food with unknown opening hours is only suggested when the car arrives within these hours of the day.
    public var unknownOpeningHours = 8..<20
    /// While driving. Few want to drive far for a coffee.
    public var maximumFoodDetour: TimeInterval = 6 * 60
    /// At most one food suggestion while driving per this distance, and one in the lists per the shorter one.
    public var foodSpacing: Double = 15_000
    public var foodListSpacing: Double = 5_000
    /// While driving, a food place is passed over when one this much better comes within `foodSpacing`.
    public var foodAdvantage = 0.05

    /// Places that are only worth a stop when they are open. A castle or a church can be seen from outside.
    public var kindsThatClose: Set<String> = ["museum", "gallery", "zoo", "theme_park", "aquarium", "water_park", "adventure_park", "miniature_golf"]
    /// With unknown opening hours, those places are only suggested when the car arrives within these hours of the day.
    public var unknownVisitingHours = 10..<17

    // Pause
    /// Standing still this long is a pause.
    public var pauseLength: TimeInterval = 10 * 60
    /// A rest area is suggested after this long without a pause, and again after `pauseRepeat`.
    public var pauseAfter: TimeInterval = 110 * 60
    public var pauseRepeat: TimeInterval = 45 * 60
    /// Close to the destination a pause can wait.
    public var pauseMinimumTimeLeft: TimeInterval = 25 * 60
    public var pauseReach: TimeInterval = 20 * 60
    /// A rest area with a longer detour is probably for the other direction.
    public var maximumPauseDetour: TimeInterval = 5 * 60

    // Live timing
    public var minimumLiveScore = 0.4
    /// Shorter than before a trip: changing plans on the road should be easy.
    public var maximumLiveDetour: TimeInterval = 10 * 60
    public var earliestNotice: TimeInterval = 5 * 60
    public var latestNotice: TimeInterval = 3 * 60
    /// For a place that came up while the app was not on screen: how close it may be and still be suggested.
    public var latestWaitingNotice: TimeInterval = 90
    public var displayDuration: TimeInterval = 20
    public var turnMargin: TimeInterval = 20
    public var minimumInterval: TimeInterval = 3 * 60

    // Arrival
    /// Standing still this close to the destination, in a straight line, counts as being there.
    public var arrivalDistance: Double = 150
    public var arrivalStandstill: TimeInterval = 8
    /// Driving on within this time means the car had only stopped on the way.
    public var arrivalRegret: TimeInterval = 2 * 60
    /// Meters per second.
    public var standingSpeed = 0.8
    public var drivingSpeed = 3.0

    // Roadside
    /// Rest areas further than this from the route belong to another road.
    public var restAreaWidth: Double = 500
    /// From this speed limit the directions are usually separated, so a rest area to the left may be out of reach.
    public var dividedRoadLimit = 100
    public var chargerWidth: Double = 1_500
    /// How far the middle of a ferry line may be from where the route crosses the water.
    public var ferryWidth: Double = 2_000
    public var ferryNotice: TimeInterval = 15 * 60
    /// Time to get in line before the ferry leaves.
    public var ferryMargin: TimeInterval = 2 * 60
    /// A road that comes back over the border within this distance has not really left. Looked at in steps.
    public var borderAhead: Double = 2_000
    public var borderStep: Double = 200
    public var borderDuration: TimeInterval = 10
    /// A border crossed while the app is hidden is shown when the app comes back, if that is within this time.
    public var borderPatience: TimeInterval = 60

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
    /// The same for stations at other roads, in a straight line.
    public var otherRoadWeatherReach: Double = 12_500
    /// A station at another road has to be this much nearer to be used.
    public var otherRoadAdvantage: Double = 3_000
    /// Within this the car is at the station.
    public var weatherHere: Double = 1_000
    /// Further away than this the temperature is shown paler.
    public var weatherFar: Double = 10_000
    public var incidentNotice: TimeInterval = 10 * 60
    /// A closed road needs time to choose another way.
    public var closedRoadNotice: TimeInterval = 30 * 60
    public var slipperyNotice: TimeInterval = 5 * 60
    public var slipperyRepeat: TimeInterval = 45 * 60
    /// A picture from a road camera is shown from this far ahead until the camera is passed.
    public var cameraDistance: Double = 1_000
    /// Closer than this, or with less time than this before the turn margin, a picture would only flash by.
    public var cameraMinimumDistance: Double = 150
    public var cameraMinimumDuration: TimeInterval = 8
    /// Pictures are fetched this long ahead, so a stretch without connection matters less.
    public var cameraPrefetch: TimeInterval = 5 * 60
    /// A picture older than this may show another road than the one ahead.
    public var cameraMaximumAge: TimeInterval = 30 * 60
    /// Shown with the picture when the station at the camera measures less than this, in meters.
    public var poorVisibility: Double = 1_000
    /// Gusts from this speed count as hard, and across the road as a side wind. Meters per second.
    public var hardGust: Double = 15
    /// For warnings. Pictures stay until the camera is passed.
    public var roadNoticeDuration: TimeInterval = 15
    public var speedCameraNotice: TimeInterval = 25
    public var speedCameraMinimumDistance: Double = 500
    /// Driving more than this over the limit is too fast, in km/h.
    public var speedMargin = 3
    /// The second and last signal comes here if the car still drives too fast.
    public var lastSignalDistance: Double = 200
    /// Closer than this there is no time left to slow down.
    public var latestSignalDistance: Double = 50
    /// Seconds between the two signals.
    public var signalInterval: TimeInterval = 5
    /// The same camera is new again after this time.
    public var speedCameraRepeat: TimeInterval = 10 * 60

    public init() {}
}
