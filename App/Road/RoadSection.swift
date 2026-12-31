import SwiftUI
import TravelCore

/// "Läget på vägen": everything known along the route, before the trip or for a passenger.
struct RoadSection: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.colorScheme) private var scheme
    @State private var showsAll = false
    @State private var showsPictures = false
    @State private var opened: OnRoad<RoadCamera>?

    private var road: RoadModel { trip.road }

    var body: some View {
        let road = trip.road
        let overview = road.overview, position = road.position
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Läget på vägen").font(.title2.bold())
                Spacer()
                if let updated = road.updatedAt { Text("Uppdaterat \(TravelFormat.clock(updated))").font(.footnote).foregroundStyle(Theme.muted).monospacedDigit() }
            }
            if road.isLoading {
                HStack(spacing: 10) { ProgressView(); Text("Hämtar läget på vägen").foregroundStyle(Theme.muted) }
            } else {
                if !road.missing.isEmpty {
                    row("wifi.slash", .secondary, String(localized: "En del uppgifter saknas"), String(localized: "Något kan ha hänt på vägen utan att det visas här."))
                }
                warnings(overview, position)
                ferries(overview, position)
                incidents(overview, position, isKnown: !road.missing.contains(.incidents))
                if !road.missing.contains(.conditions), !road.missing.contains(.stretchLines) { conditions(overview, position) }
                temperature(overview, position)
                pictures(overview, position)
            }
        }
        .sheet(item: $opened) { RoadCameraView(camera: $0, position: position, conditions: overview.conditions[$0.id]) }
    }

    @ViewBuilder private func warnings(_ overview: RoadOverview, _ position: Double) -> some View {
        ForEach(overview.warnings.filter { $0.end > position }) { warning in
            row("exclamationmark.triangle.fill", RoadTexts.color(warning.item.level), warning.item.title,
                [String(localized: "SMHI"), RoadTexts.distance(warning.start, from: position), warning.item.message].compactMap(\.self).joined(separator: " · "))
        }
    }

    private func ferries(_ overview: RoadOverview, _ position: Double) -> some View {
        ForEach(overview.ferries.filter { $0.start >= position }) { ferry in
            let arrival = RoadNotice.ferry(ferry).arrival(from: position, pace: road.pace), next = ferry.item.departures(after: arrival)
            row("ferry.fill", RoadsideStyle.ferry, RoadTexts.name(ferry.item),
                ([RoadTexts.distance(ferry.start, from: position)]
                    + (next.isEmpty ? [] : [String(localized: "du är där \(TravelFormat.clock(arrival))"), String(localized: "avgår \(RoadTexts.departures(next))")])
                    + (next.first?.isOnRequest == true ? [String(localized: "måste kallas i förväg")] : [])).joined(separator: " · "))
        }
    }

    @ViewBuilder private func incidents(_ overview: RoadOverview, _ position: Double, isKnown: Bool) -> some View {
        let ahead = overview.incidents.filter { $0.end >= position }
        let serious = ahead.filter(\.item.isSerious), other = ahead.filter { !$0.item.isSerious }
        ForEach(serious) { row($0, position) }
        if serious.contains(where: { $0.item.kind == .closed }) {
            Text("Rutten räknas inte om automatiskt på grund av avstängningen.").font(.subheadline).foregroundStyle(Theme.muted)
        }
        if serious.isEmpty, isKnown { row("checkmark.circle.fill", Color(red: 0.13, green: 0.47, blue: 0.34), String(localized: "Inga allvarliga händelser rapporterade"), nil) }
        if !other.isEmpty {
            Button { showsAll.toggle() } label: {
                HStack {
                    Label("Vägarbeten och annat: \(other.count)", systemImage: "cone.fill").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(showsAll ? 180 : 0)).foregroundStyle(Theme.muted)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if showsAll { ForEach(other) { row($0, position) } }
        }
    }

    @ViewBuilder private func conditions(_ overview: RoadOverview, _ position: Double) -> some View {
        let difficult = overview.stretches.filter { $0.item.code >= 2 && $0.end >= position }
        if let worst = difficult.max(by: { ($0.item.code, $1.start) < ($1.item.code, $0.start) }) {
            let kilometers = difficult.reduce(0) { $0 + $1.end - max($1.start, position) }
            row("snowflake", RoadTexts.cold, RoadTexts.title(worst.item),
                String(localized: "\(RoadTexts.distance(worst.start, from: position)) · besvärligt väglag på \(TravelFormat.distance(kilometers)) av vägen"))
        } else if !overview.stretches.isEmpty {
            row("road.lanes", .secondary, String(localized: "Normalt väglag"), nil)
        }
    }

    @ViewBuilder private func temperature(_ overview: RoadOverview, _ position: Double) -> some View {
        var ahead = overview
        let _ = ahead.weather.removeAll { $0.start < position }
        if let coldest = ahead.coldest, let value = coldest.item.roadTemperature {
            row("thermometer.medium", value <= trip.road.config.coldRoad ? RoadTexts.cold : .secondary, String(localized: "Kallaste vägbana \(RoadTexts.degrees(value))"),
                "\(coldest.item.name) · \(RoadTexts.distance(coldest.start, from: position))")
        }
    }

    @ViewBuilder private func pictures(_ overview: RoadOverview, _ position: Double) -> some View {
        let all = overview.cameras.filter { $0.start >= position }
        let shown = showsPictures || trip.settings.cameraPictures == .always ? all : all.filter { overview.needsPicture($0, config: trip.road.config) }
        if !shown.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(shown) { camera in
                        Button { opened = camera } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                RoadPicture(camera: camera.item).frame(width: 190, height: 118).clipShape(.rect(cornerRadius: 12, style: .continuous))
                                Text(camera.item.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(verbatim: "\(RoadTexts.distance(camera.start, from: position)) · \(RoadTexts.age(camera.item.takenAt))")
                                    .font(.caption).foregroundStyle(Theme.muted).monospacedDigit().lineLimit(1)
                            }
                            .frame(width: 190)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 164)
        }
        if shown.count < all.count {
            Button { showsPictures = true } label: {
                Label("Visa alla bilder från vägkameror: \(all.count)", systemImage: "video.fill").font(.headline).frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private func row(_ incident: OnRoad<RoadIncident>, _ position: Double) -> some View {
        let item = incident.item
        return row(RoadTexts.symbol(item.kind), RoadTexts.color(item.kind), RoadTexts.title(item),
                   [RoadTexts.distance(incident.start, from: position), item.road, item.message].compactMap(\.self).joined(separator: " · "))
    }

    private func row(_ symbol: String, _ color: Color, _ title: String, _ detail: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(color).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(4) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RoadCameraView: View {
    @Environment(\.dismiss) private var dismiss
    var camera: OnRoad<RoadCamera>
    var position: Double
    var conditions: RoadConditions?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    RoadPicture(camera: camera.item, size: .full).aspectRatio(16 / 10, contentMode: .fit).clipShape(.rect(cornerRadius: 14, style: .continuous))
                    Text(verbatim: "\(RoadTexts.distance(camera.start, from: position)) · \(RoadTexts.age(camera.item.takenAt))").font(.headline).monospacedDigit()
                    if let conditions {
                        RoadConditionsView(conditions: conditions)
                        if let humidity = conditions.weather.humidity { LabeledContent("Luftfuktighet") { Text(verbatim: "\(Int(humidity.rounded())) %") } }
                        if let dewpoint = conditions.weather.dewpoint { LabeledContent("Daggpunkt") { Text(verbatim: RoadTexts.degrees(dewpoint)) } }
                        Text("Uppmätt \(TravelFormat.clock(conditions.weather.measuredAt))").font(.footnote).foregroundStyle(Theme.muted).monospacedDigit()
                    }
                    Text(conditions == nil ? "Bild: Trafikverket" : "Bild och mätvärden: Trafikverket").font(.footnote).foregroundStyle(Theme.muted)
                }
                .padding(16)
            }
            .navigationTitle(camera.item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Klar") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
