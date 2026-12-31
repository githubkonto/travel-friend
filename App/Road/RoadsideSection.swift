import SwiftUI
import TravelCore

/// "Rast och laddning": rest areas and, for electric cars, fast chargers ahead.
struct RoadsideSection: View {
    @Environment(TripModel.self) private var trip
    @State private var showsAllRests = false
    @State private var showsAllChargers = false

    var body: some View {
        let position = trip.road.position
        let rests = trip.road.overview.restAreas.filter { $0.start >= position }, chargers = trip.road.overview.chargers.filter { $0.start >= position }
        if !rests.isEmpty || !chargers.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(trip.settings.electricCar ? "Rast och laddning" : "Rastplatser").font(.title2.bold())
                ForEach(showsAllRests ? rests : Array(rests.prefix(3))) { area in
                    row("parkingsign", RoadsideStyle.rest, area.item.name, [RoadTexts.distance(area.start, from: position), state(area.item)],
                        area.item.isOpen ? Stop(area.item) : nil)
                }
                more(rests.count - 3, $showsAllRests)
                ForEach(showsAllChargers ? chargers : Array(chargers.prefix(3))) { charger in
                    row("bolt.fill", RoadsideStyle.charger, charger.item.name, [RoadTexts.distance(charger.start, from: position), power(charger.item)],
                        Stop(name: charger.item.name, coordinate: charger.item.coordinate))
                }
                more(chargers.count - 3, $showsAllChargers)
            }
        }
    }

    private func state(_ area: RestArea) -> String {
        if !area.isOpen { return String(localized: "Stängd") }
        return ([area.isAcross ? String(localized: "vänster sida") : nil, area.isLimited ? String(localized: "delvis stängd") : nil].compactMap(\.self)
            + [RoadsideStyle.facilities(area)]).joined(separator: " · ")
    }

    private func power(_ charger: Charger) -> String {
        charger.plugs.map { String(localized: "\(charger.kw) kW · \($0) uttag") } ?? String(localized: "\(charger.kw) kW")
    }

    @ViewBuilder private func more(_ count: Int, _ showsAll: Binding<Bool>) -> some View {
        if count > 0, !showsAll.wrappedValue {
            Button("Visa \(count) till") { showsAll.wrappedValue = true }.font(.headline).frame(minHeight: 44)
        }
    }

    private func row(_ symbol: String, _ color: Color, _ title: String, _ details: [String], _ stop: Stop?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 34, height: 34)
                .background(color, in: .rect(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(2)
                Text(details.joined(separator: " · ")).font(.subheadline).foregroundStyle(Theme.muted).monospacedDigit().lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let stop {
                let isAdded = trip.isAdded(stop)
                Button { Task { await trip.toggle(stop) } } label: {
                    Image(systemName: isAdded ? "checkmark" : "plus").font(.system(size: 17, weight: .bold))
                        .foregroundStyle(isAdded ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.onAccent))
                        .frame(width: 44, height: 44)
                        .background(isAdded ? AnyShapeStyle(.quaternary) : AnyShapeStyle(Theme.accent), in: .circle)
                }
                .buttonStyle(.plain)
                .disabled(trip.isLoading)
                .accessibilityLabel(isAdded ? "Ta bort stopp" : "Lägg till stopp")
                .accessibilityValue(title)
            }
        }
    }
}
