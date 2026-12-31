#if DEBUG
import SwiftUI
import TravelCore

/// Stand-in for the map in demo mode.
struct DemoMap: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.colorScheme) private var scheme
    var path: RoutePath

    var body: some View {
        let planning = trip.phase == .planning, places = trip.places, hasNotice = trip.road.notice != nil
        let vehicle = trip.vehicle?.coordinate ?? path.coordinates[0]
        Canvas { context, size in
            let center = planning ? path.coordinate(at: path.length / 2) : vehicle
            let scale = planning ? 900.0 : 5_000.0
            func point(_ c: Coordinate) -> CGPoint {
                CGPoint(x: size.width / 2 + (c.longitude - center.longitude) * scale * 0.52,
                        y: size.height * (planning ? 0.2 : hasNotice ? 0.42 : 0.55) - (c.latitude - center.latitude) * scale)
            }
            var line = Path()
            line.addLines(path.coordinates.map(point))
            context.stroke(line, with: .color(.blue), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
            for candidate in places {
                let p = point(candidate.place.coordinate)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)), with: .color(candidate.place.category.color))
            }
            let car = point(vehicle)
            context.fill(Path(ellipseIn: CGRect(x: car.x - 11, y: car.y - 11, width: 22, height: 22)), with: .color(.orange))
        }
        .background(scheme == .dark ? Color(white: 0.17) : Color(red: 0.87, green: 0.9, blue: 0.86))
    }
}
#endif
