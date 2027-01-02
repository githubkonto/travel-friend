import Foundation
import TravelCore

extension GuidanceStep {
    /// What a service tells about a step, and about the one after it.
    struct Signs {
        var names: [String] = []
        /// Road numbers.
        var codes: [String] = []
        /// Places on the signs.
        var towards: [String] = []
        /// Which way out of a roundabout.
        var exit: Int?
    }

    /// Words the step the same way for every engine.
    /// - Parameter destination: The name of the stop, for the step that arrives there.
    init(maneuver: String, modifier: String?, signs: Signs, next: Signs?, destination: String?, distance: Double, duration: TimeInterval) {
        var road = RoadText.road(names: signs.names, codes: signs.codes)
        // Inside a roundabout there is no name; the road that matters is the one it leads to.
        if ["roundabout", "rotary"].contains(maneuver), let next { road = RoadText.road(names: next.names, codes: next.codes) }
        let towards = signs.towards.lazy.map(RoadText.clean).first { !$0.isEmpty }
        if maneuver == "arrive" {
            road = destination ?? ""
        } else if let towards, maneuver == "off ramp" || road.isEmpty {
            road = road.isEmpty ? String(localized: "Mot \(towards)") : String(localized: "\(road) mot \(towards)")
        }
        if let exit = signs.exit {
            road = road.isEmpty ? String(localized: "Avfart \(exit)") : String(localized: "Avfart \(exit) · \(road)")
        }
        self.init(maneuver: maneuver, modifier: modifier, road: road, distance: distance, duration: duration)
    }
}
