import SwiftUI
import TravelCore

/// Arrival time, time left and distance left.
struct TripBar: View {
    @Environment(\.colorScheme) private var scheme
    var arrival: Date
    var timeLeft: TimeInterval
    var distanceLeft: Double

    var body: some View {
        HStack {
            item(arrival.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().locale(Locale(identifier: "sv_SE"))), "Framme")
            item(TravelFormat.duration(timeLeft), "Kvar")
            item(TravelFormat.distance(distanceLeft), "Sträcka")
        }
        .padding(.vertical, 12)
        .background(Theme.surface(scheme))
        .clipShape(.rect(cornerRadius: Theme.corner, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 10, y: 3)
    }

    private func item(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.system(size: 25, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
