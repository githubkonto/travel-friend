import SwiftUI
import TravelCore

/// One piece of road information while driving. Leaves by itself.
struct RoadNoticeCard: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.verticalSizeClass) private var height
    var notice: RoadNotice
    var position: Double
    var pace: Double
    /// The weather at the camera, when it has a station of its own.
    var conditions: RoadConditions?
    var dismiss: () -> Void

    var body: some View {
        Group {
            switch notice {
            case .incident(let i):
                warning(RoadTexts.title(i.item), symbol: RoadTexts.symbol(i.item.kind), color: RoadTexts.color(i.item.kind), detail: i.item.road, message: i.item.message)
            case .slippery(let s):
                warning(RoadTexts.title(s.item), symbol: "snowflake", color: RoadTexts.cold, detail: nil, message: s.item.surface.joined(separator: ", "))
            case .camera(let c): camera(c)
            case .ferry(let f):
                let next = f.item.departures(after: notice.arrival(from: position, pace: pace))
                warning(RoadTexts.name(f.item), symbol: "ferry.fill", color: RoadsideStyle.ferry,
                        detail: next.first.map { String(localized: "avgår \(TravelFormat.clock($0.leaves))") },
                        message: next.count > 1 ? String(localized: "Därefter \(RoadTexts.departures(Array(next.dropFirst()), count: 2))") : nil)
            }
        }
        .background(Theme.surface(scheme))
        .clipShape(.rect(cornerRadius: Theme.corner, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 4)
    }

    private func warning(_ title: String, symbol: String, color: Color, detail: String?, message: String?) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(color, in: .rect(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 25, weight: .bold)).lineLimit(2).minimumScaleFactor(0.75)
                Text(verbatim: [RoadTexts.distance(notice.start, from: position), detail].compactMap(\.self).joined(separator: " · "))
                    .font(.system(size: 20, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                if let message, !message.isEmpty { Text(message).font(.system(size: 17)).foregroundStyle(Theme.muted).lineLimit(2) }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            close(Theme.subtle(scheme), .primary)
        }
        .padding(14)
    }

    private func camera(_ camera: OnRoad<RoadCamera>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RoadPicture(camera: camera.item)
                .frame(height: height == .compact ? 96 : 150)
                .overlay(alignment: .topTrailing) { close(.black.opacity(0.55), .white).padding(10) }
            HStack(alignment: .firstTextBaseline) {
                Text(RoadTexts.distance(camera.start, from: position)).font(.system(size: 22, weight: .bold)).monospacedDigit().fixedSize()
                Text(camera.item.name).font(.system(size: 18, weight: .medium)).lineLimit(1)
                Spacer(minLength: 8)
                Text(RoadTexts.age(camera.item.takenAt)).font(.system(size: 16)).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
            if let conditions { RoadConditionsView(conditions: conditions).padding([.horizontal, .bottom], 16) }
        }
    }

    private func close(_ fill: Color, _ text: Color) -> some View {
        Button(action: dismiss) {
            Image(systemName: "xmark").font(.system(size: 19, weight: .bold)).foregroundStyle(text)
                .frame(width: Theme.driveTarget, height: Theme.driveTarget)
                .background(fill, in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stäng")
    }
}

/// Road temperature beside the speed, and how far away it was measured.
struct RoadTemperatureView: View {
    @Environment(\.colorScheme) private var scheme
    var nearby: NearbyWeather
    var config: SuggestionConfig

    var body: some View {
        if let temperature = nearby.weather.roadTemperature {
            let isCold = nearby.weather.isWintry(below: config.coldRoad), isFar = nearby.isFar(config)
            VStack(spacing: -2) {
                HStack(spacing: 3) {
                    if isCold { Image(systemName: "snowflake").font(.system(size: 16, weight: .bold)) }
                    Text(verbatim: RoadTexts.degrees(temperature)).font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                }
                place.font(.system(size: 14, weight: .medium)).monospacedDigit().lineLimit(1).fixedSize().opacity(isFar ? 1 : 0.85)
            }
            .foregroundStyle(color(isCold: isCold, isFar: isFar))
            .padding(.horizontal, 10)
            .frame(minWidth: 62, minHeight: 50)
            .background(isCold ? RoadTexts.cold.opacity(isFar ? 0.18 : 1) : .clear, in: .rect(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: spoken(temperature)))
        }
    }

    /// Paler far away, but still easy to read.
    private func color(isCold: Bool, isFar: Bool) -> Color {
        if !isCold { return isFar ? .secondary : .primary }
        if !isFar { return .white }
        return scheme == .dark ? Color(red: 0.45, green: 0.72, blue: 0.98) : RoadTexts.cold
    }

    @ViewBuilder private var place: some View {
        if let kilometers = nearby.kilometers(config) {
            HStack(spacing: 3) {
                Text("väg")
                switch nearby.side {
                case .ahead: Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold))
                case .behind: Image(systemName: "arrow.down").font(.system(size: 12, weight: .bold))
                case .elsewhere: EmptyView()
                }
                Text("\(kilometers) km")
            }
        } else {
            Text("väg här")
        }
    }

    private func spoken(_ temperature: Double) -> String {
        let value = RoadTexts.degrees(temperature)
        guard let kilometers = nearby.kilometers(config) else { return String(localized: "Vägbanans temperatur \(value) här") }
        return switch nearby.side {
        case .ahead: String(localized: "Vägbanans temperatur \(value), \(kilometers) km fram")
        case .behind: String(localized: "Vägbanans temperatur \(value), \(kilometers) km bakåt")
        case .elsewhere: String(localized: "Vägbanans temperatur \(value), \(kilometers) km bort")
        }
    }
}

/// A speed camera close ahead. Red and larger when the car drives too fast for it.
struct SpeedCameraPill: View {
    var warning: SpeedCameraWarning

    var body: some View {
        Group {
            if warning.isTooFast, let limit = warning.limit {
                HStack(spacing: 12) {
                    SpeedLimitSign(limit: limit, size: 54)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Sänk farten").font(.system(size: 26, weight: .bold))
                        Text("Fartkamera \(TravelFormat.distance(warning.distance))").font(.system(size: 19, weight: .semibold)).monospacedDigit()
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                .foregroundStyle(.white)
                .padding(.leading, 10)
                .padding(.trailing, 18)
                .padding(.vertical, 10)
                .background(Color(red: 0.78, green: 0.10, blue: 0.12), in: .rect(cornerRadius: 20, style: .continuous))
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "camera.fill").font(.system(size: 20, weight: .bold))
                    VStack(alignment: .leading, spacing: -1) {
                        Text("Fartkamera").font(.system(size: 18, weight: .bold))
                        Text(verbatim: TravelFormat.distance(warning.distance)).font(.system(size: 18, weight: .medium)).monospacedDigit()
                    }
                }
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Theme.accent, in: .rect(cornerRadius: 18, style: .continuous))
            }
        }
        .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
        .accessibilityElement(children: .combine)
    }
}
