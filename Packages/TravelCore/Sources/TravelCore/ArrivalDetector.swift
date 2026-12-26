import Foundation

/// Notices that the car has been parked near the destination. The navigation engine only reports arrival at the very end of the
/// route, while most parking places are a bit before or beside it.
public struct ArrivalDetector: Sendable {
    private var hasDriven = false
    private var stoodSince: TimeInterval?
    private var arrivedAt: TimeInterval?
    private let config: SuggestionConfig

    public init(config: SuggestionConfig = .init()) { self.config = config }

    /// Call for every new position.
    /// - Parameters:
    ///   - speed: Meters per second.
    ///   - distance: Meters in a straight line to the destination.
    /// - Returns: True once the car stands still close to the destination. False again if it drives on soon after, since it may
    ///   have been a red light.
    public mutating func update(now: TimeInterval, speed: Double, distance: Double) -> Bool {
        if let arrivedAt {
            if speed > config.drivingSpeed, now - arrivedAt < config.arrivalRegret { reset(); hasDriven = true }
            return self.arrivedAt != nil
        }
        if speed > config.drivingSpeed { hasDriven = true }
        guard hasDriven, speed < config.standingSpeed, distance <= config.arrivalDistance else {
            stoodSince = nil
            return false
        }
        let since = stoodSince ?? now
        stoodSince = since
        if now - since >= config.arrivalStandstill { arrivedAt = now }
        return arrivedAt != nil
    }

    public mutating func reset() { self = ArrivalDetector(config: config) }
}
