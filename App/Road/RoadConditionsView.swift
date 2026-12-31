import SwiftUI
import TravelCore

/// What the weather station at a road camera measures: three values that are always there, and a line for what is out of the ordinary.
struct RoadConditionsView: View {
    @Environment(\.colorScheme) private var scheme
    var conditions: RoadConditions

    var body: some View {
        let weather = conditions.weather
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                if let road = weather.roadTemperature {
                    value(RoadTexts.degrees(road), "vägbana", color: conditions.isColdRoad ? cold : .primary)
                }
                if let air = weather.airTemperature { value(RoadTexts.degrees(air), "luft") }
                if let wind = weather.wind {
                    let color = conditions.isHardWind ? serious : .primary
                    if let gust = weather.gust {
                        value(RoadTexts.speed(wind), "byar \(Int(gust.rounded()))", color: color)
                    } else {
                        value(RoadTexts.speed(wind), "vind", color: color)
                    }
                }
            }
            if !conditions.remarks.isEmpty {
                // Two at most: more cannot be read while driving.
                HStack(spacing: 14) {
                    ForEach(conditions.remarks.prefix(2), id: \.self) { remark in
                        Label(RoadTexts.title(remark), systemImage: RoadTexts.symbol(remark))
                            .foregroundStyle(remark.isSerious ? serious : cold)
                    }
                }
                .font(.system(size: 18, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var cold: Color { scheme == .dark ? Color(red: 0.45, green: 0.72, blue: 0.98) : RoadTexts.cold }
    private var serious: Color { scheme == .dark ? Color(red: 1, green: 0.62, blue: 0.30) : Color(red: 0.75, green: 0.30, blue: 0.05) }

    private func value(_ value: String, _ label: LocalizedStringKey, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: -1) {
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(color)
            Text(label).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.muted)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
