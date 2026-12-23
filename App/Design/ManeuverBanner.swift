import SwiftUI
import TravelCore

enum ManeuverSymbol {
    /// Uses the maneuver types and modifiers of the Mapbox Directions API.
    static func name(for step: GuidanceStep) -> String {
        let modifier = step.modifier ?? ""
        switch step.maneuver {
        case "arrive": return "mappin.circle.fill"
        case "roundabout", "rotary", "roundabout turn": return "arrow.trianglehead.counterclockwise"
        case "merge": return "arrow.merge"
        case "fork", "off ramp":
            return modifier.contains("left") ? "arrow.up.left" : "arrow.up.right"
        default: break
        }
        switch modifier {
        case "left", "sharp left": return "arrow.turn.up.left"
        case "right", "sharp right": return "arrow.turn.up.right"
        case "slight left": return "arrow.up.left"
        case "slight right": return "arrow.up.right"
        case "uturn": return "arrow.uturn.down"
        default: return "arrow.up"
        }
    }
}

/// The next turn, and below it the following turns when that is enabled.
struct ManeuverBanner: View {
    var next: UpcomingManeuver
    /// Turns to list with time and distance, starting with the next one. Empty when the list is off.
    var timeline: [UpcomingManeuver] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                Image(systemName: ManeuverSymbol.name(for: next.step))
                    .font(.system(size: 50, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 64)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(TravelFormat.distance(next.distance))
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Spacer(minLength: 8)
                        if !timeline.isEmpty {
                            Text(TravelFormat.duration(next.time))
                                .font(.system(size: 24, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.8))
                        }
                    }
                    .monospacedDigit()
                    Text(road(next.step))
                        .font(.system(size: 24, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)

            if timeline.count > 1 {
                VStack(spacing: 0) {
                    ForEach(timeline.dropFirst()) { row($0) }
                }
                .padding(.vertical, 6)
                .background(Theme.bannerSecondary)
            }
        }
        .foregroundStyle(.white)
        .background(Theme.banner)
        .clipShape(.rect(cornerRadius: Theme.corner, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
    }

    private func row(_ item: UpcomingManeuver) -> some View {
        HStack(spacing: 14) {
            Image(systemName: ManeuverSymbol.name(for: item.step))
                .font(.system(size: 20, weight: .bold))
                .frame(width: 30)
            Text(road(item.step))
                .font(.system(size: 18, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 8)
            Text(TravelFormat.distance(item.distance))
                .font(.system(size: 17))
                .foregroundStyle(.white.opacity(0.75))
                .fixedSize()
            Text(TravelFormat.duration(item.time))
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .fixedSize()
                .frame(minWidth: 62, alignment: .trailing)
        }
        .monospacedDigit()
        .padding(.horizontal, 18)
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }

    private func road(_ step: GuidanceStep) -> String {
        if !step.road.isEmpty { return step.road }
        if step.maneuver == "arrive" { return String(localized: "Du är framme") }
        let modifier = step.modifier ?? ""
        let turns = ["turn", "end of road"].contains(step.maneuver)
        if modifier == "uturn" { return String(localized: "Gör en U-sväng") }
        if modifier.contains("left") { return turns ? String(localized: "Sväng vänster") : String(localized: "Håll vänster") }
        if modifier.contains("right") { return turns ? String(localized: "Sväng höger") : String(localized: "Håll höger") }
        return String(localized: "Fortsätt")
    }
}
