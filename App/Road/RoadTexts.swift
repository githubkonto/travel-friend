import SwiftUI
import TravelCore

/// Words, symbols and colours for road information. Titles and messages of events come from Trafikverket, in Swedish.
@MainActor
enum RoadTexts {
    static func distance(_ start: Double, from position: Double) -> String {
        start - position < 100 ? String(localized: "Här") : String(localized: "\(TravelFormat.distance(start - position)) fram")
    }

    static func title(_ incident: RoadIncident) -> String {
        guard incident.title.isEmpty else { return incident.title }
        return switch incident.kind {
        case .accident: String(localized: "Olycka")
        case .closed: String(localized: "Vägen avstängd")
        case .animals: String(localized: "Djur på vägen")
        case .vehicle: String(localized: "Fordon på vägen")
        case .obstacle: String(localized: "Hinder på vägen")
        case .damage: String(localized: "Skadad väg")
        case .roadwork: String(localized: "Vägarbete")
        case .restriction: String(localized: "Begränsad framkomlighet")
        }
    }

    static func title(_ stretch: RoadStretch) -> String {
        if let warning = stretch.warnings.first { return warning }
        return switch stretch.code {
        case 4: String(localized: "Is- och snövägbana")
        case 3: String(localized: "Mycket besvärligt väglag")
        case 2: String(localized: "Besvärligt väglag")
        default: String(localized: "Normalt väglag")
        }
    }

    static func symbol(_ kind: RoadIncident.Kind) -> String {
        switch kind {
        case .accident: "car.side.rear.and.collision.and.car.side.front"
        case .closed: "nosign"
        case .animals: "hare.fill"
        case .vehicle: "car.side.fill"
        case .obstacle, .damage: "exclamationmark.triangle.fill"
        case .roadwork: "cone.fill"
        case .restriction: "road.lanes"
        }
    }

    static func color(_ kind: RoadIncident.Kind) -> Color {
        switch kind {
        case .accident, .closed: Color(red: 0.78, green: 0.16, blue: 0.16)
        case .roadwork, .restriction: Color(red: 0.72, green: 0.40, blue: 0.10)
        default: Color(red: 0.80, green: 0.32, blue: 0.08)
        }
    }

    static let cold = Color(red: 0.10, green: 0.42, blue: 0.72)

    static func color(_ level: WeatherWarning.Level) -> Color {
        switch level {
        case .yellow: Theme.accent
        case .orange: Color(red: 0.93, green: 0.49, blue: 0.13)
        case .red: Color(red: 0.78, green: 0.16, blue: 0.16)
        }
    }

    /// Whole degrees with a real minus sign, and never "−0".
    static func degrees(_ value: Double) -> String {
        let whole = Int(value.rounded())
        return whole < 0 ? "−\(-whole)°" : "\(whole)°"
    }

    static func speed(_ metersPerSecond: Double) -> String { String(localized: "\(Int(metersPerSecond.rounded())) m/s") }

    static func title(_ remark: RoadConditions.Remark) -> String {
        switch remark {
        case .freezingRain: String(localized: "Underkylt regn")
        case .poorVisibility(let meters): String(localized: "Sikt \(TravelFormat.distance(meters))")
        case .sideWind: String(localized: "Hård sidvind")
        case .ice: String(localized: "Is på vägen")
        case .snowOnRoad: String(localized: "Snö på vägen")
        case .precipitation(.rain): String(localized: "Regn")
        case .precipitation(.freezingRain): String(localized: "Underkylt regn")
        case .precipitation(.snow): String(localized: "Snöfall")
        case .precipitation(.sleet): String(localized: "Snöblandat regn")
        }
    }

    static func symbol(_ remark: RoadConditions.Remark) -> String {
        switch remark {
        case .freezingRain, .precipitation(.freezingRain), .precipitation(.sleet): "cloud.sleet.fill"
        case .poorVisibility: "cloud.fog.fill"
        case .sideWind: "wind"
        case .ice, .snowOnRoad: "snowflake"
        case .precipitation(.rain): "cloud.rain.fill"
        case .precipitation(.snow): "cloud.snow.fill"
        }
    }

    static func age(_ date: Date) -> String {
        let minutes = max(0, Int(Date.now.timeIntervalSince(date) / 60))
        return minutes < 1 ? String(localized: "nyss") : String(localized: "för \(minutes) min sedan")
    }

    static func spoken(_ notice: RoadNotice, from position: Double) -> String? {
        let title: String
        switch notice {
        case .incident(let i): title = self.title(i.item)
        case .slippery(let s): title = self.title(s.item)
        case .camera: return nil
        }
        let distance = notice.start - position
        return distance < 100 ? String(localized: "\(title) här.") : String(localized: "\(title) om \(TravelFormat.distance(distance)).")
    }
}
