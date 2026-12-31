import SwiftUI
import TravelCore

/// How the trip has gone so far. Shown when the trip bar is held, and on arrival.
struct TripDetails: View {
    var progress: TripProgress
    var times: TripTimes
    /// When the car is expected to be there, or was.
    var arrival: Date

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 3)
        LazyVGrid(columns: columns, spacing: 14) {
            item(TravelFormat.distance(progress.driven), "Kört")
            item(TravelFormat.duration(times.moving), "Körtid")
            item(TravelFormat.duration(times.standing), "Stillastående")
            item(times.averageSpeed(over: progress.driven).map { String(localized: "\(Int(($0 * 3.6).rounded())) km/h") } ?? "–", "Medelfart")
            item(times.started.map { TravelFormat.clock($0) } ?? "–", "Start")
            item(delay.text, delay.label)
        }
    }

    /// A few minutes either way is as good as the forecast gets.
    private var delay: (text: String, label: LocalizedStringKey) {
        guard let late = times.delay(arrival: arrival) else { return ("–", "Mot beräknat") }
        if abs(late) < 90 { return (String(localized: "I tid"), "Mot beräknat") }
        return (TravelFormat.duration(abs(late)), late > 0 ? "Senare än beräknat" : "Före beräknat")
    }

    private func item(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(spacing: 1) {
            Text(value).font(.system(size: 21, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).minimumScaleFactor(0.8).lineLimit(2)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
