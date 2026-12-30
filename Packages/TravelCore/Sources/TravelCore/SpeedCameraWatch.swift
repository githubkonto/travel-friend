import Foundation

/// A speed camera close ahead, and whether the car drives too fast for it.
public struct SpeedCameraWarning: Hashable, Sendable {
    /// Meters.
    public var distance: Double
    /// In km/h, at the camera. nil when it is not known.
    public var limit: Int?
    public var isTooFast: Bool
}

/// Follows the speed on the way to each speed camera and decides when to call for attention. Pure state: the caller supplies the time.
public struct SpeedCameraWatch: Sendable {
    public enum Event: Hashable, Sendable {
        /// A camera has come close, and the speed is fine or the limit unknown.
        case near
        /// Too fast. Sent once for each camera.
        case tooFast
        /// Still too fast just before the camera. Sent once, and never without `tooFast` before it.
        case stillTooFast
    }

    public private(set) var warning: SpeedCameraWarning?
    private var camera: (id: String, seen: TimeInterval)?
    private var signals: [TimeInterval] = []
    private let config: SuggestionConfig

    public init(config: SuggestionConfig = .init()) { self.config = config }

    /// - Parameters:
    ///   - speed: Meters per second.
    ///   - limit: In km/h, at the camera.
    public mutating func update(_ next: OnRoad<SpeedCamera>?, position: Double, speed: Double, limit: Int?, now: TimeInterval) -> Event? {
        guard let next else { warning = nil; return nil }
        let distance = next.start - position
        // Whole km/h, as shown to the driver.
        let isTooFast = limit.map { Int((speed * 3.6).rounded()) > $0 + config.speedMargin } ?? false
        warning = SpeedCameraWarning(distance: distance, limit: limit, isTooFast: isTooFast)
        let isNew = camera?.id != next.item.id || now - (camera?.seen ?? 0) > config.speedCameraRepeat
        if isNew { camera = (next.item.id, now); signals = [] }
        if isTooFast, distance >= config.latestSignalDistance {
            if signals.isEmpty { signals = [now]; return .tooFast }
            if signals.count == 1, distance <= config.lastSignalDistance, now - signals[0] >= config.signalInterval { signals.append(now); return .stillTooFast }
        }
        return isNew ? .near : nil
    }
}
