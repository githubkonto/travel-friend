import Combine
import CoreLocation
import MapboxMaps
import MapboxNavigationCore
import SwiftUI
import TravelCore

struct TripMap: View {
    @Environment(TripModel.self) private var trip
    var select: (PlaceCandidate) -> Void

    var body: some View {
        if let backend = trip.backend as? MapboxBackend {
            MapboxTripMap(backend: backend, places: trip.places, follows: trip.phase != .planning, select: select)
        } else {
            #if DEBUG
            DemoMap()
            #endif
        }
    }
}

private struct MapboxTripMap: UIViewRepresentable {
    private static let day = StyleURI(rawValue: "mapbox://styles/mapbox/navigation-day-v1") ?? .streets
    private static let night = StyleURI(rawValue: "mapbox://styles/mapbox/navigation-night-v1") ?? .dark

    @Environment(\.colorScheme) private var scheme
    var backend: MapboxBackend
    var places: [PlaceCandidate]
    var follows: Bool
    var select: (PlaceCandidate) -> Void

    @MainActor final class Coordinator {
        var pins: PointAnnotationManager?
        var shown: [Int64] = []
        var scheme: ColorScheme?
        var follows: Bool?
        var routes: AnyCancellable?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> NavigationMapView {
        let navigation = backend.provider.navigation()
        let view = NavigationMapView(
            location: navigation.locationMatching.map(\.enhancedLocation).eraseToAnyPublisher(),
            routeProgress: navigation.routeProgress.map(\.?.routeProgress).eraseToAnyPublisher(),
            routeRefreshing: navigation.routeRefreshing,
            heading: navigation.heading,
            predictiveCacheManager: backend.provider.predictiveCacheManager)
        view.puckType = .puck2D(.navigationDefault)
        context.coordinator.pins = view.mapView.annotations.makePointAnnotationManager()
        context.coordinator.routes = backend.plannedRoutes.receive(on: DispatchQueue.main).sink { [weak view] routes in
            MainActor.assumeIsolated {
                guard let view else { return }
                if let routes { view.showcase(routes, animated: true) } else { view.removeRoutes() }
            }
        }
        return view
    }

    func updateUIView(_ view: NavigationMapView, context: Context) {
        let state = context.coordinator
        if state.scheme != scheme {
            state.scheme = scheme
            view.mapView.mapboxMap.loadStyle(scheme == .dark ? Self.night : Self.day)
        }
        if state.follows != follows {
            state.follows = follows
            // Room for the banner and the trip bar while driving, and for the list while planning.
            view.viewportPadding = follows ? UIEdgeInsets(top: 190, left: 20, bottom: 130, right: 20)
                : UIEdgeInsets(top: 110, left: 40, bottom: 580, right: 40)
            if follows { view.navigationCamera.update(cameraState: .following) }
        }
        let ids = places.map(\.id)
        guard state.shown != ids else { return }
        state.shown = ids
        state.pins?.annotations = places.map { candidate in
            var pin = PointAnnotation(id: String(candidate.id), coordinate: candidate.place.coordinate.clLocation)
            pin.image = .init(image: PinImage.image(for: candidate.place), name: "place-\(candidate.place.category.rawValue)-\(candidate.place.kind)")
            pin.tapHandler = { _ in select(candidate); return true }
            return pin
        }
    }
}

@MainActor private enum PinImage {
    static var cache: [String: UIImage] = [:]

    static func image(for place: Place) -> UIImage {
        let key = place.category.rawValue + place.kind
        if let known = cache[key] { return known }
        let pin = Image(systemName: PlaceKindStyle(place).symbol)
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(place.category.color, in: .circle)
            .overlay { Circle().strokeBorder(.white, lineWidth: 2.5) }
        let renderer = ImageRenderer(content: pin)
        renderer.scale = 3
        let image = renderer.uiImage ?? UIImage()
        cache[key] = image
        return image
    }
}

#if DEBUG
/// Stand-in for the map in demo mode.
private struct DemoMap: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let path = (trip.backend as! DemoBackend).path
        let planning = trip.phase == .planning, places = trip.places
        let vehicle = trip.vehicle?.coordinate ?? path.coordinates[0]
        Canvas { context, size in
            let center = planning ? path.coordinate(at: path.length / 2) : vehicle
            let scale = planning ? 900.0 : 5_000.0
            func point(_ c: Coordinate) -> CGPoint {
                CGPoint(x: size.width / 2 + (c.longitude - center.longitude) * scale * 0.52,
                        y: size.height * (planning ? 0.2 : 0.55) - (c.latitude - center.latitude) * scale)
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
