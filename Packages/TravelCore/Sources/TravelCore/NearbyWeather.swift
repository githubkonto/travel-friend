import Foundation

/// The road temperature that best describes the road at the car, and where it was measured.
public struct NearbyWeather: Hashable, Sendable {
    public enum Side: String, Hashable, Sendable {
        case ahead, behind
        /// At another road.
        case elsewhere
    }

    public var weather: RoadWeather
    /// Meters, along the route or else in a straight line.
    public var distance: Double
    public var side: Side

    /// Whole kilometers, as shown to the driver. nil at the station itself.
    public func kilometers(_ config: SuggestionConfig = .init()) -> Int? {
        distance < config.weatherHere ? nil : max(1, Int((distance / 1_000).rounded()))
    }

    /// Measured so far away that it says less about the road here.
    public func isFar(_ config: SuggestionConfig = .init()) -> Bool { distance > config.weatherFar }
}

extension RoadInfo {
    /// The nearest station along the route, unless one at another road is much nearer.
    public func nearbyWeather(on overview: RoadOverview, position: Double, coordinate: Coordinate, at date: Date, config: SuggestionConfig = .init()) -> NearbyWeather? {
        let onRoute = overview.weather.filter { $0.item.roadTemperature != nil && $0.item.isCurrent(on: date) && abs($0.start - position) <= config.weatherReach }
        let best = onRoute.min { abs($0.start - position) < abs($1.start - position) }
            .map { NearbyWeather(weather: $0.item, distance: abs($0.start - position), side: $0.start >= position ? .ahead : .behind) }
        let known = Set(onRoute.map(\.item.id))
        let other = weather.lazy.filter { $0.roadTemperature != nil && $0.isCurrent(on: date) && !known.contains($0.id) }
            .map { NearbyWeather(weather: $0, distance: $0.coordinate.distance(to: coordinate), side: .elsewhere) }
            .min { $0.distance < $1.distance }
            .flatMap { $0.distance <= config.otherRoadWeatherReach ? $0 : nil }
        guard let best else { return other }
        guard let other, best.distance - other.distance >= config.otherRoadAdvantage else { return best }
        return other
    }
}
