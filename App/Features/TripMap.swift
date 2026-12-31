import Combine
import CoreLocation
import MapboxMaps
import MapboxNavigationCore
import SwiftUI
import TravelCore

struct TripMap: View {
    @Environment(TripModel.self) private var trip
    /// True once the user has moved the map by hand. Set it to false to go back to the car, or to the whole route.
    @Binding var isMoved: Bool
    var select: (PlaceCandidate) -> Void

    /// Room for the trip bar and the card above it, on a phone held upright. nil without a card.
    private var cardSpace: CGFloat? {
        if let notice = trip.road.notice {
            if case .ferry = notice { return 270 }
            guard let conditions = trip.road.conditions(for: notice) else { return 330 }
            return conditions.remarks.isEmpty ? 385 : 420
        }
        if let suggestion = trip.suggestion { return suggestion.place.category == .food || suggestion.opening.isOpen ? 355 : 330 }
        return trip.pause != nil ? 340 : trip.showsDetails ? 270 : nil
    }

    var body: some View {
        if let backend = trip.backend as? MapboxBackend {
            MapboxTripMap(backend: backend, places: trip.places, incidents: trip.road.overview.incidents.map(\.item).filter(\.isSerious),
                          restAreas: trip.road.overview.restAreas.map(\.item), chargers: trip.road.overview.chargers.map(\.item), follows: trip.phase != .planning,
                          cardSpace: cardSpace, overview: trip.phase == .driving ? trip.settings.tripOverview : .figures, isExploring: trip.phase == .exploring, isOffRoute: trip.isOffRoute, isMoved: $isMoved, select: select)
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
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var height
    var backend: MapboxBackend
    var places: [PlaceCandidate]
    var incidents: [RoadIncident]
    var restAreas: [RestArea]
    var chargers: [Charger]
    var follows: Bool
    var cardSpace: CGFloat?
    var overview: AppSettings.TripOverview
    var isExploring: Bool
    var isOffRoute: Bool
    @Binding var isMoved: Bool
    var select: (PlaceCandidate) -> Void

    @MainActor final class Coordinator: NavigationMapViewDelegate {
        var pins: PointAnnotationManager?
        var shown: [String] = []
        var scheme: ColorScheme?
        var follows: Bool?
        var cardSpace: CGFloat?
        var overview: AppSettings.TripOverview?
        var isWide: Bool?
        var isMoved = false
        var setMoved: (Bool) -> Void = { _ in }
        var routes: AnyCancellable?
        var timing: Set<AnyCancelable> = []

        func navigationMapViewUserDidStartInteraction(_ navigationMapView: NavigationMapView) { setMoved(true) }

        /// Mapbox also stops following after some taps, without reporting them as an interaction.
        func navigationMapView(_ navigationMapView: NavigationMapView, didChangeCameraState cameraState: NavigationCameraState) {
            if cameraState == .idle, follows == true { setMoved(true) }
        }

        /// Shows the whole route while planning. When following the car, only the line changes and the camera is left alone.
        func show(_ routes: NavigationRoutes?, in view: NavigationMapView) {
            guard let routes else { return view.removeRoutes() }
            if follows == true {
                view.show(routes, routeAnnotationKinds: [.relativeDurationsOnAlternative])
            } else {
                // Not animated: a running animation would keep the camera from following a trip started at once.
                view.showcase(routes, animated: false)
                setMoved(false)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Traffic is shown on the route line only. On every street it hides the map.
    private static func hideSurroundingTraffic(_ map: MapboxMap) {
        for layer in map.allLayerIdentifiers where layer.id.hasPrefix("traffic-") {
            guard !layer.id.contains("oneway"), !layer.id.contains("crossing") else { continue }
            try? map.setLayerProperty(for: layer.id, property: "visibility", value: "none")
        }
    }

    func makeUIView(context: Context) -> NavigationMapView {
        let navigation = backend.provider.navigation()
        let view = NavigationMapView(
            location: backend.locations.compactMap { $0 }.eraseToAnyPublisher(),
            routeProgress: backend.progress.eraseToAnyPublisher(),
            routeRefreshing: navigation.routeRefreshing,
            heading: navigation.heading,
            predictiveCacheManager: backend.provider.predictiveCacheManager)
        // Mapbox's logo and credits must stay visible, so they sit above the bars at the bottom.
        view.mapView.ornaments.options.compass.visibility = .hidden
        view.mapView.ornaments.options.scaleBar.visibility = .hidden
        view.puckType = .puck2D(.navigationDefault)
        context.coordinator.pins = view.mapView.annotations.makePointAnnotationManager()
        let state = context.coordinator
        view.delegate = state
        state.routes = backend.plannedRoutes.receive(on: DispatchQueue.main).sink { [weak view, weak state] routes in
            MainActor.assumeIsolated {
                if let view { state?.show(routes, in: view) }
            }
        }
        #if DEBUG
        let start = Date.now
        view.mapView.mapboxMap.onStyleLoaded.observeNext { _ in print("map: style after \(Date.now.timeIntervalSince(start)) s") }.store(in: &state.timing)
        view.mapView.mapboxMap.onMapLoaded.observeNext { _ in print("map: ready after \(Date.now.timeIntervalSince(start)) s") }.store(in: &state.timing)
        #endif
        return view
    }

    func updateUIView(_ view: NavigationMapView, context: Context) {
        let state = context.coordinator
        state.setMoved = { if isMoved != $0 { isMoved = $0 } }
        let resumes = state.isMoved && !isMoved
        state.isMoved = isMoved
        // When the app is hidden, iOS takes pictures of it both light and dark. Loading a map style for each of them stops the app for almost a second.
        if state.scheme != scheme, state.scheme == nil || scenePhase != .background {
            state.scheme = scheme
            TripLog.write("mapStyle", ["night": scheme == .dark])
            view.mapView.mapboxMap.loadStyle(scheme == .dark ? Self.night : Self.day) { [weak view] _ in
                MainActor.assumeIsolated { if let map = view?.mapView.mapboxMap { Self.hideSurroundingTraffic(map) } }
            }
        }
        let changesMode = state.follows != follows, isWide = height == .compact
        if changesMode || state.cardSpace != cardSpace || state.overview != overview || state.isWide != isWide {
            state.follows = follows
            state.cardSpace = cardSpace
            state.overview = overview
            let hasCard = cardSpace != nil
            state.isWide = isWide
            // Keeps the car clear of the banner, the trip bar and the suggestion, and routes clear of the list.
            let line: CGFloat = overview == .line ? 18 : 0
            let bottom: CGFloat = follows ? (isWide ? 130 : (cardSpace ?? 130) + line) : 580
            view.viewportPadding = isWide ? (hasCard ? UIEdgeInsets(top: 110, left: 20, bottom: 110, right: 390) : UIEdgeInsets(top: 30, left: 400, bottom: 40, right: 40))
                : UIEdgeInsets(top: follows ? 190 : 110, left: follows ? 20 : 40, bottom: bottom, right: follows ? 20 : 40)
            // Without a route Mapbox centres the car and ignores the padding, which puts it behind the card on a turned phone.
            if let source = view.navigationCamera.viewportDataSource as? MobileViewportDataSource {
                let movesCar = isWide && hasCard && isExploring
                source.options.followingCameraOptions.paddingUpdatesAllowed = !movesCar
                if movesCar { source.currentNavigationCameraOptions.followingCamera.padding = view.viewportPadding }
            }
            // On a turned phone the trip bar is to the left and the suggestion to the right.
            view.mapView.ornaments.options.logo.margins = CGPoint(x: overview == .bar ? 72 : 12, y: isWide ? 84 + line : bottom - 24)
            view.mapView.ornaments.options.attributionButton.margins = CGPoint(x: 12, y: isWide ? (hasCard ? 213 : 4) : bottom - 24)
        }
        // Near a turn Mapbox frames the turn. Off the route that would leave the car outside the picture.
        if let source = view.navigationCamera.viewportDataSource as? MobileViewportDataSource,
           source.options.followingCameraOptions.pitchNearManeuver.enabled == isOffRoute {
            source.options.followingCameraOptions.pitchNearManeuver.enabled = !isOffRoute
        }
        if follows, changesMode || resumes {
            view.mapView.camera.cancelAnimations()
            view.navigationCamera.update(cameraState: .following)
        } else if resumes, let routes = backend.plannedRoutes.value {
            state.show(routes, in: view)
        }
        let roadside = restAreas.map { ("rest" + $0.id, $0.coordinate, PinImage.rest) } + chargers.map { ("charger" + $0.id, $0.coordinate, PinImage.charger) }
        let ids = places.map { String($0.id) } + incidents.map(\.id) + roadside.map(\.0)
        guard state.shown != ids else { return }
        state.shown = ids
        // The places come last, so that they are drawn on top.
        state.pins?.annotations = roadside.map { id, coordinate, image in
            var pin = PointAnnotation(id: id, coordinate: coordinate.clLocation)
            pin.image = image
            return pin
        } + places.map { candidate in
            var pin = PointAnnotation(id: String(candidate.id), coordinate: candidate.place.coordinate.clLocation)
            pin.image = .init(image: PinImage.image(for: candidate.place), name: "place-\(candidate.place.category.rawValue)-\(candidate.place.kind)")
            pin.tapHandler = { _ in select(candidate); return true }
            return pin
        } + incidents.compactMap { incident in
            guard let start = incident.line.first else { return nil }
            var pin = PointAnnotation(id: incident.id, coordinate: start.clLocation)
            pin.image = .init(image: PinImage.image(for: incident.kind), name: "incident-\(incident.kind.rawValue)")
            return pin
        }
    }
}

@MainActor private enum PinImage {
    static var cache: [String: UIImage] = [:]

    static var rest: PointAnnotation.Image { .init(image: image("rest", symbol: "parkingsign", color: RoadsideStyle.rest, size: 24), name: "rest") }
    static var charger: PointAnnotation.Image { .init(image: image("charger", symbol: "bolt.fill", color: RoadsideStyle.charger, size: 24), name: "charger") }

    static func image(for place: Place) -> UIImage {
        image(place.category.rawValue + place.kind, symbol: PlaceKindStyle(place).symbol, color: place.category.color)
    }

    static func image(for kind: RoadIncident.Kind) -> UIImage {
        image("incident" + kind.rawValue, symbol: RoadTexts.symbol(kind), color: RoadTexts.color(kind))
    }

    private static func image(_ key: String, symbol: String, color: Color, size: CGFloat = 34) -> UIImage {
        if let known = cache[key] { return known }
        let pin = Image(systemName: symbol)
            .font(.system(size: size * 0.47, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: .circle)
            .overlay { Circle().strokeBorder(.white, lineWidth: size > 30 ? 2.5 : 2) }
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
