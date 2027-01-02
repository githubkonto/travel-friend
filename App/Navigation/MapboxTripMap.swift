import Combine
import CoreLocation
import MapboxMaps
import MapboxNavigationCore
import SwiftUI
import TravelCore

/// The map of Mapbox, with the route and the car of `MapboxBackend`.
struct MapboxTripMap: UIViewRepresentable {
    private static let day = StyleURI(rawValue: "mapbox://styles/mapbox/navigation-day-v1") ?? .streets
    private static let night = StyleURI(rawValue: "mapbox://styles/mapbox/navigation-night-v1") ?? .dark

    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var height
    var backend: MapboxBackend
    var content: TripMapContent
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
        let follows = content.follows, cardSpace = content.cardSpace, overview = content.overview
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
            let line = content.lineSpace, bottom = content.bottomSpace
            view.viewportPadding = content.padding(isWide: isWide)
            // Without a route Mapbox centres the car and ignores the padding, which puts it behind the card on a turned phone.
            if let source = view.navigationCamera.viewportDataSource as? MobileViewportDataSource {
                let movesCar = isWide && hasCard && content.isExploring
                source.options.followingCameraOptions.paddingUpdatesAllowed = !movesCar
                if movesCar { source.currentNavigationCameraOptions.followingCamera.padding = view.viewportPadding }
            }
            // On a turned phone the trip bar is to the left and the suggestion to the right.
            view.mapView.ornaments.options.logo.margins = CGPoint(x: overview == .bar ? 72 : 12, y: isWide ? 84 + line : bottom - 24)
            view.mapView.ornaments.options.attributionButton.margins = CGPoint(x: 12, y: isWide ? (hasCard ? 213 : 4) : bottom - 24)
        }
        // Near a turn Mapbox frames the turn. Off the route that would leave the car outside the picture.
        if let source = view.navigationCamera.viewportDataSource as? MobileViewportDataSource,
           source.options.followingCameraOptions.pitchNearManeuver.enabled == content.isOffRoute {
            source.options.followingCameraOptions.pitchNearManeuver.enabled = !content.isOffRoute
        }
        if follows, changesMode || resumes {
            view.mapView.camera.cancelAnimations()
            view.navigationCamera.update(cameraState: .following)
        } else if resumes, let routes = backend.plannedRoutes.value {
            state.show(routes, in: view)
        }
        let pins = content.pins, ids = pins.map(\.id)
        guard state.shown != ids else { return }
        state.shown = ids
        state.pins?.annotations = pins.map { pin in
            var annotation = PointAnnotation(id: pin.id, coordinate: pin.coordinate.clLocation)
            annotation.image = .init(image: pin.image, name: pin.imageName)
            if let candidate = pin.candidate { annotation.tapHandler = { _ in select(candidate); return true } }
            return annotation
        }
    }
}
