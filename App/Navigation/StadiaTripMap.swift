#if DEBUG
import Combine
import MapLibre
import SwiftUI
import TravelCore

/// The map of MapLibre with tiles from Stadia Maps, and the car of `StadiaBackend`.
struct StadiaTripMap: UIViewRepresentable {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var height
    var backend: StadiaBackend
    var key: String
    var content: TripMapContent
    @Binding var isMoved: Bool
    var select: (PlaceCandidate) -> Void

    private func style(_ scheme: ColorScheme) -> URL? {
        var url = URLComponents(string: "https://tiles.stadiamaps.com/styles/\(scheme == .dark ? "alidade_smooth_dark" : "osm_bright").json")
        url?.queryItems = [URLQueryItem(name: "api_key", value: key)]
        return url?.url
    }

    func makeCoordinator() -> Coordinator { Coordinator(backend: backend) }

    func makeUIView(context: Context) -> MLNMapView {
        let state = context.coordinator
        let view = MLNMapView(frame: .zero, styleURL: style(scheme))
        state.scheme = scheme
        state.view = view
        view.delegate = state
        view.automaticallyAdjustsContentInset = false
        view.compassView.isHidden = true
        view.logoView.isHidden = true
        view.tintColor = UIColor(red: 0.19, green: 0.42, blue: 0.97, alpha: 1)
        view.attributionButtonPosition = .bottomRight
        view.addSubview(state.credits)
        // The map only shows the positions it is given. Asking for them is up to `StadiaBackend`.
        view.locationManager = state
        view.showsUserLocation = true
        return view
    }

    func updateUIView(_ view: MLNMapView, context: Context) {
        let state = context.coordinator
        state.setMoved = { if isMoved != $0 { isMoved = $0 } }
        state.select = select
        let resumes = state.isMoved && !isMoved
        state.isMoved = isMoved
        // When the app is hidden, iOS takes pictures of it both light and dark. Loading a map style for each of them stops the app.
        if state.scheme != scheme, scenePhase != .background {
            state.scheme = scheme
            TripLog.write("mapStyle", ["night": scheme == .dark])
            view.styleURL = style(scheme)
        }
        let isWide = height == .compact, padding = content.padding(isWide: isWide)
        if state.padding != padding {
            state.padding = padding
            let hasCard = content.cardSpace != nil, edge = content.bottomSpace - 24
            view.attributionButtonMargins = CGPoint(x: 12, y: isWide ? (hasCard ? 213 : 4) : edge)
            state.place(credits: CGPoint(x: content.overview == .bar ? 72 : 12, y: isWide ? 84 + content.lineSpace : edge), in: view)
            // The place of the car is asked for again when the inset changes.
            view.setContentInset(.zero, animated: true, completionHandler: nil)
        }
        let changesMode = state.follows != content.follows
        state.follows = content.follows
        if content.follows, changesMode || resumes { state.follow() }
        if !content.follows {
            if changesMode {
                view.userTrackingMode = .none
                view.minimumPitch = 0
            }
            if changesMode || resumes { state.showWholeRoute() }
        }
        state.pins = content.pins
    }

    @MainActor final class Coordinator: NSObject {
        weak var view: MLNMapView?
        var scheme: ColorScheme?
        var follows: Bool?
        var padding = UIEdgeInsets.zero
        var isMoved = false
        var setMoved: (Bool) -> Void = { _ in }
        var select: (PlaceCandidate) -> Void = { _ in }
        /// What the app wants to show. The stops of the route are added to them.
        var pins: [MapPin] = [] { didSet { showPins() } }
        weak var delegate: (any MLNLocationManagerDelegate)?
        let credits = UILabel()
        private let backend: StadiaBackend
        private let asker = CLLocationManager()
        private var positions: AnyCancellable?
        private var routes: AnyCancellable?
        private var shownRoutes: StadiaBackend.ShownRoutes?
        /// The line ahead is drawn in two parts, so that only a short one has to be changed for every position.
        private var nearEnd = 0.0
        private var shown: [String: PinAnnotation] = [:]
        private var creditEdges: [NSLayoutConstraint] = []
        private var zoom: Double?
        /// Is to follow the car as soon as it is known where it is.
        private var waitsForPosition = false

        init(backend: StadiaBackend) {
            self.backend = backend
            super.init()
            credits.text = String(localized: "© Stadia Maps © OpenMapTiles © OpenStreetMap")
            credits.font = .systemFont(ofSize: 9)
            credits.textColor = .secondaryLabel
            credits.backgroundColor = .systemBackground.withAlphaComponent(0.5)
            credits.translatesAutoresizingMaskIntoConstraints = false
            routes = backend.shownRoutes.sink { [weak self] routes in
                MainActor.assumeIsolated { self?.show(routes) }
            }
        }

        func place(credits margin: CGPoint, in view: UIView) {
            NSLayoutConstraint.deactivate(creditEdges)
            creditEdges = [credits.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: margin.x),
                           credits.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -margin.y)]
            NSLayoutConstraint.activate(creditEdges)
        }

        private func showPins() {
            let pins = pins + (shownRoutes.map { routes in
                routes.stops.enumerated().map { .stop($0.element, isDestination: $0.offset == routes.stops.count - 1) }
            } ?? [])
            guard let view, Set(pins.map(\.id)) != Set(shown.keys) else { return }
            let wanted = Dictionary(pins.map { ($0.id, $0) }) { first, _ in first }
            let gone = shown.filter { wanted[$0.key] == nil }
            view.removeAnnotations(Array(gone.values))
            for id in gone.keys { shown[id] = nil }
            let new = pins.filter { shown[$0.id] == nil }.map(PinAnnotation.init)
            for annotation in new { shown[annotation.pin.id] = annotation }
            view.addAnnotations(new)
        }

        // MARK: The route

        private static let line = (near: "route-near", far: "route-far", others: "route-others")

        private func show(_ routes: StadiaBackend.ShownRoutes?) {
            shownRoutes = routes
            drawRoutes()
            showPins()
            if follows == false, routes != nil {
                showWholeRoute()
                setMoved(false)
            }
        }

        /// Called when there is another route, and when the map has loaded another style, which has no lines yet.
        fileprivate func drawRoutes() {
            guard let style = view?.style else { return }
            addLayers(to: style)
            let others = shownRoutes?.others.map { Self.shape(of: $0, from: 0, to: $0.length) } ?? []
            (style.source(withIdentifier: Self.line.others) as? MLNShapeSource)?.shape = MLNMultiPolylineFeature(polylines: others.compactMap { $0 })
            nearEnd = 0
            drawLine(speed: 0)
        }

        /// The line begins at the car. What has been driven is not shown.
        fileprivate func drawLine(speed: Double) {
            guard let style = view?.style, let near = style.source(withIdentifier: Self.line.near) as? MLNShapeSource,
                  let far = style.source(withIdentifier: Self.line.far) as? MLNShapeSource else { return }
            guard let path = shownRoutes?.main else {
                near.shape = nil
                far.shape = nil
                return
            }
            // The arrow glides to its new place for a second, and the line must not begin ahead of it.
            let position = max(0, (backend.progress?.position ?? 0) - speed * 1.2)
            if nearEnd == 0 || nearEnd - position < 1_500 && nearEnd < path.length {
                nearEnd = min(path.length, position + 4_000)
                far.shape = Self.shape(of: path, from: nearEnd, to: path.length)
            }
            near.shape = Self.shape(of: path, from: position, to: nearEnd)
        }

        private static func shape(of path: RoutePath, from start: Double, to end: Double) -> MLNPolylineFeature? {
            guard end > start else { return nil }
            let points = path.points(from: start, to: end).map(\.clLocation)
            return MLNPolylineFeature(coordinates: points, count: UInt(points.count))
        }

        /// Below the names of roads and places.
        private func addLayers(to style: MLNStyle) {
            guard style.source(withIdentifier: Self.line.near) == nil else { return }
            let names = style.layers.first { $0 is MLNSymbolStyleLayer }
            let isDark = scheme == .dark
            let blue = UIColor(red: 0.19, green: 0.42, blue: 0.97, alpha: 1)
            let edge = isDark ? UIColor(red: 0.05, green: 0.12, blue: 0.35, alpha: 1) : UIColor(red: 0.09, green: 0.24, blue: 0.65, alpha: 1)
            let pale = UIColor(red: 0.47, green: 0.57, blue: 0.75, alpha: 1)
            func add(_ name: String, _ source: MLNSource, _ color: UIColor, _ width: Double) {
                let layer = MLNLineStyleLayer(identifier: name, source: source)
                layer.lineColor = NSExpression(forConstantValue: color)
                layer.lineCap = NSExpression(forConstantValue: "round")
                layer.lineJoin = NSExpression(forConstantValue: "round")
                layer.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 6, width * 0.45, 12, width * 0.6, 17, width * 1.4])
                if let names { style.insertLayer(layer, below: names) } else { style.addLayer(layer) }
            }
            // A line must keep its bends also far away, but not every point of them.
            let sources = [Self.line.others, Self.line.far, Self.line.near].map { MLNShapeSource(identifier: $0, shape: nil, options: [.simplificationTolerance: 0.4]) }
            for source in sources { style.addSource(source) }
            add("route-others-line", sources[0], pale, 8)
            // All edges first, so that no edge is drawn across the line where its two parts meet.
            for source in sources.dropFirst() { add(source.identifier + "-edge", source, edge, 11) }
            for source in sources.dropFirst() { add(source.identifier + "-line", source, blue, 8) }
        }

        func showWholeRoute() {
            // Before it has a size the map cannot fit anything. It asks again when it has been laid out.
            guard let view, let routes = shownRoutes, view.bounds.width > 0, view.bounds.height > 0 else { return }
            let all = ([routes.main] + routes.others).flatMap(\.coordinates).map(\.clLocation)
            // Looking straight down, which has to be set before the route can be fitted.
            let camera = view.camera
            camera.pitch = 0
            camera.heading = 0
            camera.centerCoordinate = all[0]
            view.setCamera(camera, animated: false)
            view.setVisibleCoordinates(all, count: UInt(all.count), edgePadding: padding, direction: 0, duration: 0, animationTimingFunction: nil)
        }

        // MARK: Camera

        /// Closer in town than on the motorway, and before a turn.
        private func bestZoom(speed: Double) -> Double {
            let kmh = speed * 3.6, usual = max(14.6, min(16.8, 17.1 - kmh / 45))
            return backend.progress.map { $0.toTurn < 400 } ?? false ? max(15.6, usual) : usual
        }

        func follow() {
            guard let view else { return }
            guard let location = backend.locations.value else { return waitsForPosition = true }
            waitsForPosition = false
            let zoom = bestZoom(speed: location.speed)
            self.zoom = zoom
            // A new map starts at 0°, 0°. Gliding from there would download, and pay for, hundreds of tiles on the way.
            let center = CLLocation(latitude: view.centerCoordinate.latitude, longitude: view.centerCoordinate.longitude)
            if center.distance(from: location) > 20_000 { view.setCenter(location.coordinate, zoomLevel: zoom, animated: false) }
            view.minimumPitch = 45
            view.maximumPitch = 45
            view.setUserTrackingMode(.followWithCourse, animated: true) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, let view = self.view, view.userTrackingMode == .followWithCourse, let zoom = self.zoom else { return }
                    view.setZoomLevel(zoom, animated: true)
                }
            }
        }

        /// Changes the zoom only when the speed has changed clearly, so that the map is calm.
        fileprivate func adjustZoom(speed: Double) {
            guard let view, view.userTrackingMode == .followWithCourse, let zoom else { return }
            let wanted = bestZoom(speed: speed)
            guard abs(wanted - zoom) > 0.4 else { return }
            self.zoom = wanted
            view.setZoomLevel(wanted, animated: true)
        }

        // MARK: The road

        /// Reads the name of the road from the map.
        fileprivate func readRoad(at location: CLLocation) {
            guard let source = view?.style?.source(withIdentifier: "openmaptiles") as? MLNVectorTileSource,
                  UIApplication.shared.applicationState == .active else { return }
            let roads = source.features(sourceLayerIdentifiers: ["transportation_name"], predicate: nil).flatMap { feature -> [NamedRoad] in
                func text(_ key: String) -> String { feature.attribute(forKey: key) as? String ?? "" }
                let name = RoadText.road(names: [text("name")], codes: text("ref").components(separatedBy: ";"))
                guard !name.isEmpty else { return [] }
                let lines: [MLNMultiPoint] = (feature as? MLNMultiPolylineFeature)?.polylines ?? (feature as? MLNPolylineFeature).map { [$0] } ?? []
                return lines.map { line in
                    NamedRoad(name: name, line: (0..<Int(line.pointCount)).map { Coordinate(line.coordinates[$0]) })
                }
            }
            backend.sees(road: nameOfRoad(at: Coordinate(location.coordinate), course: location.course, among: roads))
        }
    }
}

private final class PinAnnotation: MLNPointAnnotation {
    let pin: MapPin

    init(_ pin: MapPin) {
        self.pin = pin
        super.init()
        coordinate = pin.coordinate.clLocation
    }

    required init?(coder: NSCoder) { nil }
}

/// The car: an arrow lying on the map, pointing where the car goes.
private final class CarView: MLNUserLocationAnnotationView {
    private let arrow = CAShapeLayer()

    override init(annotation: (any MLNAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 46, height: 46)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 23, y: 3))
        path.addLine(to: CGPoint(x: 39, y: 41))
        path.addLine(to: CGPoint(x: 23, y: 33))
        path.addLine(to: CGPoint(x: 7, y: 41))
        path.close()
        arrow.frame = bounds
        arrow.path = path.cgPath
        arrow.fillColor = UIColor(red: 0.19, green: 0.42, blue: 0.97, alpha: 1).cgColor
        arrow.strokeColor = UIColor.white.cgColor
        arrow.lineWidth = 4
        arrow.lineJoin = .round
        arrow.shadowOpacity = 0.3
        arrow.shadowRadius = 3
        arrow.shadowOffset = CGSize(width: 0, height: 2)
        layer.addSublayer(arrow)
    }

    required init?(coder: NSCoder) { nil }

    /// Called for every picture of the map.
    override func update() {
        guard let mapView, let course = userLocation?.location?.course else { return }
        var place = CATransform3DMakeRotation(mapView.camera.pitch * .pi / 180, 1, 0, 0)
        // Without a known course the arrow points to the north.
        place = CATransform3DRotate(place, (max(0, course) - mapView.direction) * .pi / 180, 0, 0, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrow.transform = place
        CATransaction.commit()
    }
}

extension StadiaTripMap.Coordinator: @preconcurrency MLNMapViewDelegate {
    func mapView(_ mapView: MLNMapView, imageFor annotation: any MLNAnnotation) -> MLNAnnotationImage? {
        guard let pin = (annotation as? PinAnnotation)?.pin, !pin.isStop else { return nil }
        return mapView.dequeueReusableAnnotationImage(withIdentifier: pin.imageName) ?? MLNAnnotationImage(image: pin.image, reuseIdentifier: pin.imageName)
    }

    func mapView(_ mapView: MLNMapView, viewFor annotation: any MLNAnnotation) -> MLNAnnotationView? {
        if annotation is MLNUserLocation { return CarView(annotation: annotation, reuseIdentifier: nil) }
        // Views lie above pictures, so a stop is never hidden by the places around it.
        guard let pin = (annotation as? PinAnnotation)?.pin, pin.isStop else { return nil }
        let view = MLNAnnotationView(annotation: annotation, reuseIdentifier: nil), picture = UIImageView(image: pin.image)
        view.frame = picture.bounds
        view.addSubview(picture)
        return view
    }

    /// Leaves out the numbers of county roads, such as "C 693", which are not on signs.
    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
        let code: [Any] = ["to-string", ["get", "ref"]]
        let isSigned = NSPredicate(mglJSONObject: ["any", ["in", ["slice", code, 0, 1], ["literal", (1...9).map(String.init)]],
                                                   ["all", ["==", ["slice", code, 0, 2], "E "], ["<", ["length", code], 5]], ["==", code, "E 265"]])
        for case let layer as MLNSymbolStyleLayer in style.layers where layer.identifier.contains("shield") {
            layer.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [layer.predicate, isSigned].compactMap { $0 })
        }
        defer { drawRoutes() }
        guard scheme == .dark else { return }
        // The dark style is made for showing data on, and its roads are nearly as dark as the ground.
        for case let layer as MLNLineStyleLayer in style.layers where layer.identifier.hasPrefix("highway_") && !layer.identifier.hasSuffix("casing") {
            let white = layer.identifier.contains("motorway") ? 0.62 : layer.identifier.contains("major") ? 0.5 : layer.identifier.contains("minor") ? 0.36 : nil
            if let white { layer.lineColor = NSExpression(forConstantValue: UIColor(white: white, alpha: 1)) }
        }
    }

    func mapView(_ mapView: MLNMapView, didSelect annotation: any MLNAnnotation) {
        mapView.deselectAnnotation(annotation, animated: false)
        if let candidate = (annotation as? PinAnnotation)?.pin.candidate { select(candidate) }
    }

    func mapView(_ mapView: MLNMapView, didChange mode: MLNUserTrackingMode, animated: Bool) {
        if mode != .followWithCourse, follows == true { setMoved(true) }
    }

    /// The map goes on following after a pinch. Then the next change of speed would undo the zoom the user chose.
    func mapView(_ mapView: MLNMapView, regionWillChangeWith reason: MLNCameraChangeReason, animated: Bool) {
        let byHand: MLNCameraChangeReason = [.gesturePan, .gesturePinch, .gestureRotate, .gestureZoomIn, .gestureZoomOut, .gestureOneFingerZoom, .gestureTilt]
        guard !reason.isDisjoint(with: byHand) else { return }
        if follows == false { return setMoved(true) }
        if mapView.userTrackingMode != .none { mapView.userTrackingMode = .none }
    }

    /// Where on the screen the car is: in the lower part of what nothing covers.
    func mapViewUserLocationAnchorPoint(_ mapView: MLNMapView) -> CGPoint {
        let free = mapView.bounds.inset(by: padding)
        return CGPoint(x: free.midX, y: free.height > 0 ? free.minY + free.height * 0.8 : mapView.bounds.midY)
    }
}

/// Gives the map the positions of the backend.
extension StadiaTripMap.Coordinator: @preconcurrency MLNLocationManager {
    var authorizationStatus: CLAuthorizationStatus { asker.authorizationStatus }
    var headingOrientation: CLDeviceOrientation { get { .portrait } set {} }

    func startUpdatingLocation() {
        positions = backend.locations.compactMap { $0 }.sink { [weak self] location in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.delegate?.locationManager(self, didUpdate: [location])
                if self.waitsForPosition { self.follow() }
                self.adjustZoom(speed: location.speed)
                if self.backend.progress != nil { self.drawLine(speed: location.speed) }
                self.readRoad(at: location)
            }
        }
    }

    func stopUpdatingLocation() { positions = nil }
    func requestAlwaysAuthorization() {}
    func requestWhenInUseAuthorization() {}
    func startUpdatingHeading() {}
    func stopUpdatingHeading() {}
    func dismissHeadingCalibrationDisplay() {}
}
#endif
