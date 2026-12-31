import SwiftUI
import TravelCore

/// Suggests a rest area after a long time behind the wheel.
struct PauseCard: View {
    @Environment(\.colorScheme) private var scheme
    var area: OnRoad<RestArea>
    var position: Double
    var drivenFor: TimeInterval
    var accept: () -> Void
    var dismiss: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "cup.and.heat.waves.fill").font(.system(size: 34, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 76, height: 76)
                    .background(RoadsideStyle.rest, in: .rect(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(TravelFormat.duration(drivenFor)) utan paus").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.muted)
                    Text("Rastplats \(area.item.name)").font(.system(size: 24, weight: .bold)).lineLimit(2).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true)
                    Text(RoadTexts.distance(area.start, from: position)).font(.system(size: 18, weight: .medium)).monospacedDigit()
                    Text(RoadsideStyle.facilities(area.item)).font(.system(size: 17)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 10) {
                Button(action: dismiss) { Text("Inte nu").driveButton(fill: Theme.subtle(scheme), text: .primary) }
                Button(action: accept) { Text("Lägg till stopp").driveButton(fill: Theme.accent, text: Theme.onAccent) }
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .panel(scheme)
    }
}

/// Words, colours and symbols for rest areas, chargers and ferries.
@MainActor
enum RoadsideStyle {
    static let rest = Color(red: 0.10, green: 0.36, blue: 0.62)
    static let charger = Color(red: 0.10, green: 0.48, blue: 0.40)
    static let ferry = Color(red: 0.08, green: 0.32, blue: 0.50)

    static func facilities(_ area: RestArea) -> String {
        let words = RestArea.Facility.allCases.filter(area.facilities.contains).map { facility in
            switch facility {
            case .toilet: String(localized: "toalett")
            case .picnicFacilities: String(localized: "bord")
            case .playground: String(localized: "lekplats")
            case .dumpingStation: String(localized: "latrintömning")
            }
        }
        let text = words.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// The name of the municipality just entered, like the blue signs at the roadside.
struct BorderSign: View {
    var crossing: BorderWatch.Crossing

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(crossing.municipality.name).font(.system(size: 20, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
            if crossing.entersCounty { Text(crossing.municipality.county).font(.system(size: 16, weight: .semibold)).opacity(0.9).lineLimit(1) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(red: 0.0, green: 0.33, blue: 0.62), in: .rect(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.white.opacity(0.9), lineWidth: 1.5).padding(3) }
        .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
        .accessibilityElement(children: .combine)
    }
}
