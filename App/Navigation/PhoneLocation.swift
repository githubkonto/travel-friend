import CoreLocation
import TravelCore

/// The position of the phone itself, without help from a navigation engine.
@MainActor
final class PhoneLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    var onUpdate: ((CLLocation) -> Void)?
    private let manager = CLLocationManager()

    /// - Parameter driving: Every position, as exact as possible, also while the screen is off.
    func start(driving: Bool = false) {
        manager.delegate = self
        manager.desiredAccuracy = driving ? kCLLocationAccuracyBestForNavigation : kCLLocationAccuracyBest
        manager.distanceFilter = driving ? kCLDistanceFilterNone : 10
        manager.activityType = driving ? .automotiveNavigation : .other
        manager.pausesLocationUpdatesAutomatically = !driving
        manager.allowsBackgroundLocationUpdates = driving
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let last = locations.last { onUpdate?(last) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

extension Coordinate {
    init(_ c: CLLocationCoordinate2D) { self.init(latitude: c.latitude, longitude: c.longitude) }
    var clLocation: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
