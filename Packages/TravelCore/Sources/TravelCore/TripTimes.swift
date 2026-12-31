import Foundation

/// How the time of a trip was spent, and whether it is late.
public struct TripTimes: Equatable, Sendable {
    public private(set) var started: Date?
    /// Seconds with the car rolling, and standing still.
    public private(set) var moving: TimeInterval = 0
    public private(set) var standing: TimeInterval = 0
    /// Seconds since the trip began or since the latest real pause, short stops included.
    public private(set) var sincePause: TimeInterval = 0
    /// The arrival that was expected when the trip began, moved by the detours the driver has chosen since then.
    public private(set) var expectedArrival: Date?
    private var last: (date: Date, isMoving: Bool)?
    private var stoodFor: TimeInterval = 0
    private let config: SuggestionConfig

    public init(config: SuggestionConfig = .init()) { self.config = config }

    public static func == (a: Self, b: Self) -> Bool {
        a.started == b.started && a.moving == b.moving && a.standing == b.standing && a.expectedArrival == b.expectedArrival && a.sincePause == b.sincePause
    }

    /// Call for every new position. The time since the previous one is counted as what the car did then.
    public mutating func update(now: Date, speed: Double) {
        started = started ?? now
        if let last {
            let passed = max(0, now.timeIntervalSince(last.date))
            sincePause += passed
            if last.isMoving {
                moving += passed
            } else {
                standing += passed
                stoodFor += passed
                if stoodFor >= config.pauseLength { sincePause = 0 }
            }
        }
        let isMoving = speed >= config.standingSpeed
        if isMoving { stoodFor = 0 }
        last = (now, isMoving)
    }

    /// The first expected arrival is what later ones are compared with.
    public mutating func expect(_ arrival: Date) { expectedArrival = expectedArrival ?? arrival }

    /// The driver chose another way or a stop, which is not a delay.
    public mutating func addDetour(_ seconds: TimeInterval) { expectedArrival?.addTimeInterval(seconds) }

    /// Positive when the trip is late.
    public func delay(arrival: Date) -> TimeInterval? { expectedArrival.map { arrival.timeIntervalSince($0) } }

    /// Meters per second while the car was rolling. nil until there is enough to say anything.
    public func averageSpeed(over distance: Double) -> Double? {
        moving >= 60 && distance >= 500 ? distance / moving : nil
    }
}

/// Decides when to suggest a rest area for a pause.
public struct PauseAdvisor: Sendable {
    private var advisedAt: TimeInterval?
    private let config: SuggestionConfig
    public init(config: SuggestionConfig = .init()) { self.config = config }

    /// The rest area to suggest now, or nil. The caller asks for its detour and shows it when nothing else is on screen.
    /// - Parameter sincePause: Seconds driven without a real pause.
    public func suggestion(sincePause: TimeInterval, position: Double, pace: Double, timeLeft: TimeInterval, areas: [OnRoad<RestArea>]) -> OnRoad<RestArea>? {
        guard sincePause >= config.pauseAfter, timeLeft >= config.pauseMinimumTimeLeft,
              advisedAt.map({ sincePause < $0 || sincePause - $0 >= config.pauseRepeat }) ?? true else { return nil }
        return areas.first {
            let time = ($0.start - position) / max(pace, 5)
            return $0.item.isOpen && time >= config.latestNotice && time <= config.pauseReach
        }
    }

    public mutating func advised(sincePause: TimeInterval) { advisedAt = sincePause }
}
