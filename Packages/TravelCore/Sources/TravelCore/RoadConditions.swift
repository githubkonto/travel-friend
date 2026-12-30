import Foundation

/// The weather at a road camera, and what of it a driver should notice.
public struct RoadConditions: Hashable, Sendable {
    public enum Remark: Hashable, Sendable {
        case freezingRain
        case poorVisibility(meters: Double)
        case sideWind
        case ice, snowOnRoad
        case precipitation(RoadWeather.Precipitation)

        /// Stands out from the rest.
        public var isSerious: Bool {
            switch self {
            case .freezingRain, .poorVisibility, .sideWind: true
            case .ice, .snowOnRoad, .precipitation: false
            }
        }
    }

    public var weather: RoadWeather
    /// Only what is out of the ordinary, the most important first.
    public var remarks: [Remark] = []
    public var isColdRoad: Bool
    public var isHardWind: Bool

    /// - Parameter heading: Direction of travel at the camera.
    public init(weather: RoadWeather, heading: Double, config: SuggestionConfig = .init()) {
        self.weather = weather
        isColdRoad = weather.roadTemperature.map { $0 <= config.coldRoad } ?? false
        isHardWind = weather.gust.map { $0 >= config.hardGust } ?? false
        if weather.precipitation == .freezingRain { remarks.append(.freezingRain) }
        if let visibility = weather.visibility, visibility < config.poorVisibility { remarks.append(.poorVisibility(meters: visibility)) }
        if let gust = weather.gust, let direction = weather.windDirection,
           gust * abs(sin((direction - heading) * .pi / 180)) >= config.hardGust { remarks.append(.sideWind) }
        if weather.hasIce { remarks.append(.ice) }
        if weather.hasSnow { remarks.append(.snowOnRoad) }
        if let falling = weather.precipitation, falling != .freezingRain { remarks.append(.precipitation(falling)) }
    }
}
