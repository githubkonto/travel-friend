import SwiftUI
import TravelCore

/// Whether a food place is open on arrival. Empty for other places.
struct OpeningText: View {
    var candidate: PlaceCandidate

    var body: some View {
        if candidate.place.category == .food || candidate.opening.isOpen {
            switch candidate.opening {
            case .open(let until?): Text("Öppet till \(Self.hour(until))")
            case .open(nil): Text("Öppet")
            case .always: Text("Öppet dygnet runt")
            case .closed: Text("Stängt när du är framme")
            case .unknown: Text("Öppettider okända")
            }
        }
    }

    /// "20" on the hour, otherwise "20:30".
    private static func hour(_ date: Date) -> String {
        let clock = TravelFormat.clock(date)
        return clock.hasSuffix(":00") ? String(clock.prefix(2)) : clock
    }
}

/// A place in the "Längs vägen" list before the trip.
struct PlaceCard<Picture: View>: View {
    @Environment(\.colorScheme) private var scheme
    var candidate: PlaceCandidate
    var isAdded: Bool
    var toggle: () -> Void
    @ViewBuilder var picture: Picture

    var body: some View {
        let style = PlaceKindStyle(candidate.place)
        VStack(alignment: .leading, spacing: 0) {
            picture
                .frame(maxWidth: .infinity)
                .frame(height: 150)
                .clipped()
                .overlay(alignment: .topLeading) {
                    Label { Text(style.title) } icon: { Image(systemName: style.symbol) }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(candidate.place.category.color, in: .capsule)
                        .padding(10)
                }
            VStack(alignment: .leading, spacing: 6) {
                Text(candidate.place.name).font(.title3.bold()).lineLimit(2)
                if let summary = candidate.place.summary {
                    Text(summary).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(2)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(TravelFormat.distance(candidate.distanceAhead)) in på resan")
                        Text(detour).foregroundStyle(Theme.muted)
                        OpeningText(candidate: candidate).foregroundStyle(Theme.muted)
                    }
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    Spacer()
                    Button(action: toggle) {
                        Label { Text(isAdded ? "Tillagd" : "Lägg till") } icon: { Image(systemName: isAdded ? "checkmark" : "plus") }
                            .font(.subheadline.bold())
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .foregroundStyle(isAdded ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.onAccent))
                            .background(isAdded ? Theme.subtle(scheme) : Theme.accent, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
            .padding(14)
        }
        .background(Theme.surface(scheme))
        .clipShape(.rect(cornerRadius: Theme.corner, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
    }

    private var detour: LocalizedStringKey {
        if candidate.detour < 60 { return "Längs vägen" }
        let time = TravelFormat.duration(candidate.detour)
        return candidate.detourIsExact ? "\(time) omväg" : "ca \(time) omväg"
    }
}
