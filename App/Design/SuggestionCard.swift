import SwiftUI
import TravelCore

/// One live suggestion while driving. Readable at a glance, with two large answers.
struct SuggestionCard<Picture: View>: View {
    @Environment(\.colorScheme) private var scheme
    var candidate: PlaceCandidate
    /// "Lägg till stopp" on a planned trip, "Kör hit" without a destination.
    var acceptTitle: LocalizedStringResource
    var accept: () -> Void
    var dismiss: () -> Void
    @ViewBuilder var picture: Picture

    var body: some View {
        let style = PlaceKindStyle(candidate.place)
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                picture
                    .frame(width: 104, height: 104)
                    .clipShape(.rect(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Label { Text(style.title) } icon: { Image(systemName: style.symbol) }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(scheme == .dark ? AnyShapeStyle(.secondary) : AnyShapeStyle(candidate.place.category.color))
                    Text(candidate.place.name)
                        .font(.system(size: 25, weight: .bold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                    Text(distanceAndDetour)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    OpeningText(candidate: candidate)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(candidate.opening.isOpen ? AnyShapeStyle(scheme == .dark ? Theme.openAtNight : Theme.open) : AnyShapeStyle(.secondary))
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 10) {
                Button(action: dismiss) {
                    Text("Inte nu").driveButton(fill: Theme.subtle(scheme), text: .primary)
                }
                Button(action: accept) {
                    Text(acceptTitle).driveButton(fill: Theme.accent, text: Theme.onAccent)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Theme.surface(scheme))
        .clipShape(.rect(cornerRadius: Theme.corner, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 4)
    }

    private var distanceAndDetour: String {
        let ahead = TravelFormat.distance(candidate.distanceAhead)
        let detour = TravelFormat.duration(candidate.detour)
        if candidate.detour < 60 { return String(localized: "\(ahead) fram · längs vägen") }
        return candidate.detourIsExact
            ? String(localized: "\(ahead) fram · \(detour) omväg")
            : String(localized: "\(ahead) fram · ca \(detour) omväg")
    }
}

/// Used when a place has no picture, or before it has loaded.
struct PlaceSymbolTile: View {
    var place: Place
    var body: some View {
        Rectangle()
            .fill(place.category.color.gradient)
            .overlay {
                Image(systemName: PlaceKindStyle(place).symbol)
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.white)
            }
    }
}

private extension View {
    func driveButton(fill: Color, text: Color) -> some View {
        font(.system(size: 20, weight: .bold))
            .foregroundStyle(text)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: Theme.driveTarget)
            .background(fill, in: .rect(cornerRadius: 16, style: .continuous))
            .contentShape(.rect)
    }
}
