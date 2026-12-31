import SwiftUI
import TravelCore

/// Arrival time, time left and distance left, and below them a thin line for the whole trip when it is given.
struct TripBar: View {
    @Environment(\.colorScheme) private var scheme
    var arrival: Date
    var timeLeft: TimeInterval
    var distanceLeft: Double
    var progress: TripProgress?
    var marks: [TripMark] = []

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                item(TravelFormat.clock(arrival), "Framme")
                item(TravelFormat.duration(timeLeft), "Kvar")
                item(TravelFormat.distance(distanceLeft), "Sträcka")
            }
            if let progress { TripLine(progress: progress, marks: marks).padding(.horizontal, 18).padding(.bottom, 2) }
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
            Text(label).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The whole trip as a thin line: what is driven, the car and the stops.
struct TripLine: View {
    @Environment(\.colorScheme) private var scheme
    var progress: TripProgress
    var marks: [TripMark]

    var body: some View {
        GeometryReader { space in
            let width = space.size.width, car = progress.offset(of: progress.driven, length: width), middle = space.size.height / 2
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track(scheme)).frame(height: 6)
                Capsule().fill(Theme.driven(scheme)).frame(width: max(6, car), height: 6)
            }
            .frame(height: space.size.height)
            ForEach(marks.filter(\.isStop)) { stop in
                Circle().fill(Theme.accent).stroke(Theme.onAccent, lineWidth: 2).frame(width: 12, height: 12)
                    .position(x: progress.offset(of: stop.start, length: width), y: middle)
            }
            Circle().fill(Theme.driven(scheme)).stroke(Theme.surface(scheme), lineWidth: 3).frame(width: 17, height: 17)
                .position(x: car, y: middle)
        }
        .frame(height: 8)
        .accessibilityElement()
        .accessibilityLabel("\(TravelFormat.distance(progress.driven)) av \(TravelFormat.distance(progress.total)) körda")
    }
}

/// The whole trip as an upright bar where the car moves up, with what lies ahead and how far away it is.
struct TripColumn: View {
    private static let symbol: CGFloat = 26, top: CGFloat = 38, bottom: CGFloat = 20
    @Environment(\.colorScheme) private var scheme
    var progress: TripProgress
    var marks: [TripMark]

    var body: some View {
        GeometryReader { space in
            // Below a large card there may be too little room to tell anything.
            if space.size.height >= 130 { column(space.size.height) }
        }
        .frame(width: 130)
        .accessibilityHidden(true)
    }

    private func column(_ height: CGFloat) -> some View {
        let length = height - Self.top - Self.bottom, middle: CGFloat = 24
        let y = { (offset: Double) in Self.top + length - offset }
        let car = progress.offset(of: progress.driven, length: length)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).fill(Theme.surface(scheme))
                .frame(width: 48, height: height)
                .shadow(color: .black.opacity(0.2), radius: 10, y: 3)
            Capsule().fill(Theme.track(scheme)).frame(width: 8, height: length).position(x: middle, y: y(length / 2))
            Capsule().fill(Theme.driven(scheme)).frame(width: 8, height: max(8, car)).position(x: middle, y: y(max(8, car) / 2))
            Image(systemName: "flag.checkered").font(.system(size: 17, weight: .bold)).position(x: middle, y: 20)
            ForEach(marks.filter { $0.kind == .speedCamera }) { mark in
                Capsule().fill(.primary).frame(width: 16, height: 3).position(x: middle, y: y(progress.offset(of: mark.start, length: length)))
            }
            ForEach(progress.place(marks.filter { $0.kind != .speedCamera }, length: length, size: Self.symbol + 2), id: \.mark.id) { mark, offset in
                symbol(mark.kind).position(x: middle, y: y(offset))
                Text(mark.start - progress.driven < 100 ? String(localized: "Här") : TravelFormat.distance(mark.start - progress.driven))
                    .font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit()
                    .padding(.horizontal, 9).frame(height: Self.symbol)
                    .background(Theme.surface(scheme), in: .capsule)
                    .shadow(color: .black.opacity(0.2), radius: 4, y: 1)
                    .fixedSize()
                    .offset(x: 54, y: y(offset) - Self.symbol / 2)
            }
            Image(systemName: "location.north.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.accent)
                .frame(width: Self.symbol, height: Self.symbol)
                .background(Theme.banner, in: .circle)
                .overlay { Circle().stroke(.white, lineWidth: 2.5) }
                .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                .position(x: middle, y: y(car))
        }
    }

    private func symbol(_ kind: TripMark.Kind) -> some View {
        let (name, color): (String, Color) = switch kind {
        case .stop: ("mappin", Theme.accent)
        case .ferry: ("ferry.fill", RoadsideStyle.ferry)
        case .restArea: ("parkingsign", RoadsideStyle.rest)
        case .charger: ("bolt.fill", RoadsideStyle.charger)
        case .incident(let kind, _): (RoadTexts.symbol(kind), RoadTexts.color(kind))
        case .camera, .speedCamera: ("camera.fill", Color(red: 0.24, green: 0.36, blue: 0.48))
        }
        return Image(systemName: name).resizable().scaledToFit().fontWeight(.bold).frame(width: 14, height: 14)
            .foregroundStyle(kind.isStop ? Theme.onAccent : .white)
            .frame(width: Self.symbol, height: Self.symbol)
            .background(color, in: .circle)
            .overlay { Circle().stroke(Theme.surface(scheme), lineWidth: 2) }
    }
}

private extension TripMark {
    var isStop: Bool { kind.isStop }
}

private extension TripMark.Kind {
    var isStop: Bool { if case .stop = self { true } else { false } }
}
