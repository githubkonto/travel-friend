import Foundation

public enum RoadNotice: Hashable, Sendable {
    case incident(OnRoad<RoadIncident>)
    case slippery(OnRoad<RoadStretch>)
    case camera(OnRoad<RoadCamera>)

    /// Matters for safety, so it may take the place of a suggestion.
    public var isUrgent: Bool { if case .camera = self { false } else { true } }

    /// Stays the same while distances change.
    public var key: String {
        switch self {
        case .incident(let i): "incident-\(i.item.id)-\(i.pass)"
        case .slippery(let s): "slippery-\(s.item.id)-\(s.pass)"
        case .camera(let c): "camera-\(c.item.id)-\(c.pass)"
        }
    }

    /// The same notice placed anew. nil when it is no longer ahead or no longer true.
    func updated(from overview: RoadOverview) -> RoadNotice? {
        switch self {
        case .incident(let old): overview.incidents.first { $0.id == old.id }.map(RoadNotice.incident)
        case .slippery(let old): overview.stretches.first { $0.id == old.id && $0.item.isSlippery }.map(RoadNotice.slippery)
        case .camera(let old): overview.cameras.first { $0.id == old.id }.map(RoadNotice.camera)
        }
    }

    public var start: Double {
        switch self {
        case .incident(let i): i.start
        case .slippery(let s): s.start
        case .camera(let c): c.start
        }
    }

    public var end: Double {
        switch self {
        case .incident(let i): i.end
        case .slippery(let s): s.end
        case .camera(let c): c.end
        }
    }
}

/// Decides when road information may interrupt the driver. Pure state: the caller supplies the time.
public struct RoadNoticeScheduler: Sendable {
    public struct Situation: Sendable {
        public var now: TimeInterval
        /// Meters driven along the path that the overview was made for.
        public var position: Double
        /// Meters per second expected over the next minutes.
        public var pace: Double
        /// Seconds to the next turn, or nil when there is none.
        public var timeToTurn: TimeInterval?
        public var warnings: Bool
        public var pictures: Bool
        /// Show pictures only where they add something.
        public var picturesWhenNeeded: Bool
        /// A place is being suggested. Pictures wait for it.
        public var isBusy: Bool
        /// False when a notice would be neither seen nor heard. It then waits.
        public var isNoticed: Bool

        public init(now: TimeInterval, position: Double, pace: Double, timeToTurn: TimeInterval?, warnings: Bool = true, pictures: Bool = true,
                    picturesWhenNeeded: Bool = false, isBusy: Bool = false, isNoticed: Bool = true) {
            self.now = now; self.position = position; self.pace = pace; self.timeToTurn = timeToTurn
            self.warnings = warnings; self.pictures = pictures; self.picturesWhenNeeded = picturesWhenNeeded; self.isBusy = isBusy; self.isNoticed = isNoticed
        }
    }

    public private(set) var active: RoadNotice?
    private var shownAt: TimeInterval = 0
    private var shownIncidents: Set<String> = []
    private var closedCameras: Set<String> = []
    private var lastSlippery: (time: TimeInterval, code: Int)?
    private var earlierSlippery: (time: TimeInterval, code: Int)?
    private let config: SuggestionConfig

    public init(config: SuggestionConfig = .init()) { self.config = config }

    @discardableResult
    public mutating func update(_ s: Situation, overview: RoadOverview) -> RoadNotice? {
        guard s.isNoticed else {
            takeBack()
            return nil
        }
        let turnIsClose = s.timeToTurn.map { $0 < config.turnMargin } ?? false
        if let current = active {
            let stays = current.isUrgent ? s.warnings && s.now - shownAt < config.roadNoticeDuration : s.pictures && !s.isBusy
            active = stays && !turnIsClose ? current.updated(from: overview) : nil
            if let shown = active {
                if shown.end < s.position { active = nil }
                // A warning takes the place of a picture, which comes back if the camera is still ahead.
                else if shown.isUrgent || urgent(s, overview) == nil { return shown }
            }
            active = nil
        }
        guard !turnIsClose, let next = urgent(s, overview) ?? picture(s, overview) else { return nil }
        switch next {
        case .incident(let i): shownIncidents.insert(i.item.id)
        case .slippery(let stretch): earlierSlippery = lastSlippery; lastSlippery = (s.now, stretch.item.code)
        case .camera: break
        }
        active = next
        shownAt = s.now
        return next
    }

    /// The app was hidden before the notice had been shown long enough, so it counts as not shown.
    private mutating func takeBack() {
        switch active {
        case .incident(let i): shownIncidents.remove(i.item.id)
        case .slippery: lastSlippery = earlierSlippery
        case .camera, nil: break
        }
        active = nil
    }

    private func urgent(_ s: Situation, _ overview: RoadOverview) -> RoadNotice? {
        guard s.warnings else { return nil }
        let pace = max(s.pace, 5)
        func time(to start: Double) -> TimeInterval { (start - s.position) / pace }
        let incident = overview.incidents.first {
            $0.item.isSerious && $0.end > s.position && !shownIncidents.contains($0.item.id)
                && time(to: $0.start) <= ($0.item.kind == .closed ? config.closedRoadNotice : config.incidentNotice)
        }
        if let incident { return .incident(incident) }
        let slippery = overview.stretches.first {
            $0.item.isSlippery && $0.end > s.position && time(to: $0.start) <= config.slipperyNotice && isNews($0.item.code, s.now)
        }
        return slippery.map(RoadNotice.slippery)
    }

    /// The camera the car is about to pass.
    private func picture(_ s: Situation, _ overview: RoadOverview) -> RoadNotice? {
        guard s.pictures, !s.isBusy else { return nil }
        if let turn = s.timeToTurn, turn < config.turnMargin + config.cameraMinimumDuration { return nil }
        let window = config.cameraMinimumDistance...config.cameraDistance
        let camera = overview.cameras.first {
            window.contains($0.start - s.position) && !closedCameras.contains($0.item.id)
                && (!s.picturesWhenNeeded || overview.needsPicture($0, config: config))
        }
        return camera.map(RoadNotice.camera)
    }

    private func isNews(_ code: Int, _ now: TimeInterval) -> Bool {
        guard let lastSlippery else { return true }
        return code > lastSlippery.code || now - lastSlippery.time >= config.slipperyRepeat
    }

    /// The driver closed the notice. It does not come back.
    public mutating func dismiss() {
        if case .camera(let c) = active { closedCameras.insert(c.item.id) }
        active = nil
    }

    public mutating func reset() { self = RoadNoticeScheduler(config: config) }
}

extension RoadOverview {
    /// The next speed camera, once it is close enough to warn about.
    public func speedCamera(ahead position: Double, speed: Double, config: SuggestionConfig = .init()) -> OnRoad<SpeedCamera>? {
        let reach = max(config.speedCameraMinimumDistance, speed * config.speedCameraNotice)
        return speedCameras.first { $0.start >= position && $0.start - position <= reach }
    }

    /// The latest measurement that best describes the road at the car.
    public func weather(at position: Double, on date: Date, config: SuggestionConfig = .init()) -> RoadWeather? {
        weather.filter { $0.item.roadTemperature != nil && abs($0.start - position) <= config.weatherReach && $0.item.isCurrent(on: date) }
            .min { abs($0.start - position) < abs($1.start - position) }?.item
    }
}

extension RoadInfo {
    /// For roads without a station of their own.
    public func weather(near position: Coordinate, on date: Date, config: SuggestionConfig = .init()) -> RoadWeather? {
        weather.filter { $0.roadTemperature != nil && $0.isCurrent(on: date) }
            .map { ($0, $0.coordinate.distance(to: position)) }
            .filter { $0.1 <= config.weatherReach / 2 }
            .min { $0.1 < $1.1 }?.0
    }
}

extension RoadWeather {
    /// Stations sometimes stop reporting, while the service still returns their last value.
    public func isCurrent(on date: Date) -> Bool { date.timeIntervalSince(measuredAt) <= RoadFeed.weather.maximumAge }
}
