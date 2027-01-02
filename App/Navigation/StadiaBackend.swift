#if DEBUG
import Combine
import CoreLocation
import TravelCore

/// The trial of driving without Mapbox. Uses the position of the phone as it is, so the car can be drawn a little beside the road.
/// Routes and guidance do not work yet.
@MainActor
final class StadiaBackend: NavigationBackend {
    var onEvent: ((NavigationEvent) -> Void)?
    /// Where the car is, also when no trip is running. Keeps its course when the car stands still.
    let locations = CurrentValueSubject<CLLocation?, Never>(nil)
    let traffic = MapTraffic()
    private let phone: PhoneLocation?
    private var road: (name: String?, at: CLLocation)?
    private var counting: Task<Void, Never>?

    /// - Parameter phone: nil in tests, which call `receive` themselves.
    init(phone: PhoneLocation? = PhoneLocation()) {
        self.phone = phone
        DeadZone.onChange = { [traffic] in traffic.isOffline = $0 }
        if DeadZone.requested?.lowerBound == 0 { DeadZone.start() }
        phone?.onUpdate = { [weak self] in self?.receive($0) }
        phone?.start()
    }

    func receive(_ location: CLLocation) {
        let last = locations.value
        // A bad position is worse than none, unless it is the first one.
        guard location.horizontalAccuracy >= 0, last == nil || location.horizontalAccuracy <= 100 else { return }
        // The course is noise, or missing, when the car hardly moves.
        let isMoving = location.speed > 1 && location.course >= 0
        let course = isMoving ? location.course : last?.course ?? -1
        let here = CLLocation(coordinate: location.coordinate, altitude: location.altitude, horizontalAccuracy: location.horizontalAccuracy,
                              verticalAccuracy: location.verticalAccuracy, course: course, speed: max(0, location.speed), timestamp: location.timestamp)
        locations.send(here)
        // The map does not read the road while the app is hidden, and then the name is soon that of another road.
        let name = road.flatMap { $0.at.distance(from: here) < 300 ? $0.name : nil }
        onEvent?(.vehicle(Vehicle(coordinate: Coordinate(here.coordinate), course: course >= 0 ? course : nil, speed: here.speed,
                                  roadName: name, accuracy: here.horizontalAccuracy)))
    }

    /// Called by the map, which knows the names of the roads it draws. nil when it cannot tell which road the car is on.
    func sees(road name: String?) {
        if let here = locations.value { road = (name, here) }
    }

    func startFreeDrive() {
        phone?.stop()
        phone?.start(driving: true)
        DeadZone.start()
        _ = traffic.take()
        counting = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                self?.logTraffic()
            }
        }
    }

    func stop() {
        logTraffic()
        counting?.cancel()
        counting = nil
        phone?.stop()
        phone?.start()
    }

    private func logTraffic() {
        guard counting != nil else { return }
        let count = traffic.take()
        TripLog.write("mapTraffic", ["tiles": count.tiles, "other": count.other])
    }

    // MARK: Not yet

    func planRoutes(to stops: [Stop]) async throws -> [RouteOption] { throw NavigationFailure.noRoute }
    func selectRoute(_ id: Int) async {}
    func clearPlan() {}
    func startGuidance() throws { throw NavigationFailure.noRoute }
    func updateStops(_ stops: [Stop]) async throws { throw NavigationFailure.noRoute }
    func travelTime(to stops: [Stop]) async throws -> TimeInterval { throw NavigationFailure.noRoute }
}

/// Finds nothing, until the trial has a search.
struct NoSearch: DestinationSearch {
    func suggestions(for text: String, near: Coordinate?) async throws -> [SearchHit] { [] }
    func stop(for hit: SearchHit) async throws -> Stop? { nil }
    func coordinate(of address: PostalAddress) async throws -> Coordinate? { nil }
}
#endif
