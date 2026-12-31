import Foundation
import Testing
import TravelCore
@testable import TravelFriend

/// Navigation engine under the test's control.
@MainActor
private final class FakeBackend: NavigationBackend {
    var onEvent: ((NavigationEvent) -> Void)?
    var plannedStops: [[Stop]] = []
    var updatedStops: [[Stop]] = []
    var started = 0, stopped = 0, freeDrives = 0
    var fails = false
    var detour = 420.0
    var delay: Duration?
    /// Like a phone with one bar: after this many answers, requests neither succeed nor fail.
    var answersLeft = Int.max
    private(set) var hanging = 0
    // Along Omberg, past Alvastra, to Vadstena and Motala.
    var path = RoutePath(coordinates: [(58.235, 14.655), (58.290, 14.672), (58.345, 14.715), (58.446, 14.888), (58.538, 15.036)]
        .map { Coordinate(latitude: $0.0, longitude: $0.1) }, duration: 2_000)!

    func planRoutes(to stops: [Stop]) async throws -> [RouteOption] {
        plannedStops.append(stops)
        if let delay { try? await Task.sleep(for: delay) }
        if fails { throw NavigationFailure.noPosition }
        return [RouteOption(id: 0, name: "Väg 50", path: path, distance: path.length, duration: path.duration)]
    }
    func selectRoute(_ id: Int) async {}
    func clearPlan() {}
    func startGuidance() throws { started += 1; onEvent?(.route(path)) }
    func startFreeDrive() { freeDrives += 1 }
    func stop() { stopped += 1 }
    func updateStops(_ stops: [Stop]) async throws {
        if fails { throw NavigationFailure.noRoute }
        updatedStops.append(stops)
    }
    func travelTime(to stops: [Stop]) async throws -> TimeInterval {
        if answersLeft == 0 { hanging += 1; try await Task.sleep(for: .seconds(60)) }
        answersLeft -= 1
        return 2_000 + Double(stops.count - 1) * detour
    }

    /// By default 2 km into the trip, with the ruins of Alvastra a few minutes ahead.
    func drive(traveled: Double = 2_000, timeToTurn: TimeInterval = 600) {
        onEvent?(.vehicle(Vehicle(coordinate: path.coordinate(at: traveled), course: 10, speed: 22)))
        onEvent?(.guidance(Guidance(steps: [], stepIndex: 0, stepDistanceRemaining: 9_000, stepDurationRemaining: timeToTurn,
                                    distanceRemaining: path.length - traveled, durationRemaining: 2_000, distanceTraveled: traveled)))
    }
}

@MainActor @Suite(.serialized) struct TripModelTests {
    private let backend = FakeBackend()
    private let trip: TripModel
    private let motala = Stop(name: "Motala", coordinate: Coordinate(latitude: 58.538, longitude: 15.036))

    init() throws {
        let store = UserDefaults(suiteName: "tests")!
        store.removePersistentDomain(forName: "tests")
        store.set(false, forKey: "voice")
        trip = TripModel(backend: backend, settings: AppSettings(store: store),
                         database: Bundle.main.url(forResource: "places", withExtension: "sqlite"))
        // An ordinary Wednesday at noon, since the time decides which places are suggested.
        let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 7, hour: 12))!
        trip.clock = { noon }
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        try #require(condition())
    }

    @Test func planFindsPlacesAndConfirmsDetours() async throws {
        await trip.plan(to: motala)
        #expect(trip.phase == .planning)
        try await wait { trip.places.contains(where: \.detourIsExact) }
        #expect(trip.places.allSatisfy { $0.distanceAhead >= 3_000 })
        #expect(trip.places.first(where: \.detourIsExact)?.detour == 420)
    }

    @Test func stopsAreKeptInDrivingOrder() async throws {
        await trip.plan(to: motala)
        try await wait { trip.places.count >= 3 }
        let first = trip.places.first!, last = trip.places.last!
        await trip.toggleStop(last)
        await trip.toggleStop(first)
        #expect(backend.plannedStops.last?.map(\.name) == [first.place.name, last.place.name, "Motala"])
        await trip.toggleStop(last)
        #expect(backend.plannedStops.last?.map(\.name) == [first.place.name, "Motala"])
    }

    @Test func missingPositionIsExplained() async {
        backend.fails = true
        await trip.plan(to: motala)
        #expect(trip.problem == .noPosition)
        #expect(!trip.isLoading)
    }

    @Test func cancelledPlanIgnoresLateAnswer() async throws {
        backend.delay = .milliseconds(100)
        let planning = Task { await trip.plan(to: motala) }
        try await wait { trip.phase == .planning && !backend.plannedStops.isEmpty }
        trip.cancelPlan()
        await planning.value
        #expect(trip.phase == .home)
        #expect(trip.routes.isEmpty)
        #expect(!trip.isLoading)
    }

    @Test func liveSuggestionCanBeAddedAsStop() async throws {
        await trip.plan(to: motala)
        trip.startTrip()
        #expect(trip.phase == .driving)
        backend.drive()
        try await wait { trip.suggestion?.detourIsExact == true }
        let name = trip.suggestion!.place.name
        await trip.acceptSuggestion()
        #expect(trip.suggestion == nil)
        #expect(backend.updatedStops.last?.map(\.name) == [name, "Motala"])
    }

    @Test func onlyFoodThatIsOpenOnArrivalIsListed() async throws {
        trip.settings.categories = [.food]
        // A Wednesday in October, at noon and at night.
        let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 7, hour: 12))!
        trip.clock = { noon }
        await trip.plan(to: motala)
        try await wait { trip.places.contains(where: \.opening.isOpen) }
        let unwanted = trip.places.filter { $0.place.category != .food || $0.opening == .closed || $0.isProbablyClosed || $0.place.isFastFood }
        #expect(unwanted.isEmpty)
        trip.clock = { noon.addingTimeInterval(15 * 3_600) }
        await trip.plan(to: motala)
        try await Task.sleep(for: .seconds(1))
        #expect(trip.places.isEmpty, "neither closed places nor those with unknown hours")
    }

    @Test func drivenDistanceSurvivesANewRoute() async throws {
        await trip.plan(to: motala)
        trip.startTrip()
        backend.drive(traveled: 6_000)
        #expect(trip.progress.driven == 6_000)
        backend.onEvent?(.route(backend.path))
        backend.drive(traveled: 1_000)
        #expect(trip.progress.driven == 7_000)
        trip.endTrip()
        #expect(trip.progress.driven == 0)
    }

    @Test func tappingTheTripBarGoesThroughAllThreeAndIsRemembered() {
        #expect(trip.settings.tripOverview == .figures)
        trip.changeOverview()
        #expect(trip.settings.tripOverview == .line)
        trip.changeOverview()
        #expect(trip.settings.tripOverview == .bar)
        #expect(AppSettings(store: UserDefaults(suiteName: "tests")!).tripOverview == .bar)
        trip.changeOverview()
        #expect(trip.settings.tripOverview == .figures)
    }

    @Test func stopIsMarkedOnTheTrip() async throws {
        await trip.plan(to: motala)
        trip.startTrip()
        backend.drive()
        try await wait { trip.suggestion?.detourIsExact == true }
        let name = trip.suggestion!.place.name
        await trip.acceptSuggestion()
        #expect(trip.marks.map(\.kind) == [.stop(name)])
        #expect(trip.marks[0].start > 2_000 && trip.marks[0].start < trip.progress.total)
    }

    @Test func placesWithALongRealDetourAreNeverSuggested() async throws {
        backend.detour = 960
        await trip.plan(to: motala)
        trip.startTrip()
        backend.drive()
        try await Task.sleep(for: .seconds(2.5))
        #expect(trip.suggestion == nil)
    }

    @Test func noSuggestionCloseToATurn() async throws {
        await trip.plan(to: motala)
        backend.onEvent?(.vehicle(Vehicle(coordinate: backend.path.coordinates[0], course: 10, speed: 22)))
        trip.startTrip()
        try await Task.sleep(for: .seconds(1.5))
        #expect(trip.suggestion == nil, "the distance to the next turn is not known yet")
        backend.drive(timeToTurn: 15)
        try await Task.sleep(for: .seconds(1.5))
        #expect(trip.suggestion == nil)
        backend.drive(timeToTurn: 600)
        try await wait { trip.suggestion != nil }
    }

    @Test func hangingRequestsDoNotHoldUpSuggestions() async throws {
        await trip.plan(to: motala)
        backend.answersLeft = 1
        trip.startTrip()
        backend.drive()
        try await wait { trip.suggestion != nil }
        #expect(backend.hanging == 1)
        #expect(trip.suggestion?.detourIsExact == true)
        backend.drive(traveled: 2_100, timeToTurn: 10)
        try await wait { trip.suggestion == nil }
        trip.endTrip()
    }

    @Test func leavingTheRouteWithoutAConnectionIsShown() async throws {
        await trip.plan(to: motala)
        trip.startTrip()
        backend.drive()
        try await wait { trip.suggestion != nil }
        backend.onEvent?(.rerouting(true))
        try await Task.sleep(for: .seconds(2))
        #expect(!trip.isOffRoute, "a quick new route needs no message")
        backend.onEvent?(.rerouting(false))
        backend.onEvent?(.rerouting(true))
        try await wait { trip.isOffRoute && trip.suggestion == nil }
        backend.onEvent?(.route(backend.path))
        #expect(!trip.isOffRoute)
    }

    @Test func findingBackToTheRouteEndsTheMessage() async throws {
        await trip.plan(to: motala)
        trip.startTrip()
        backend.onEvent?(.rerouting(true))
        try await Task.sleep(for: .seconds(5.5))
        #expect(trip.isOffRoute)
        backend.onEvent?(.rerouting(false))
        try await Task.sleep(for: .seconds(6.5))
        #expect(!trip.isOffRoute)
    }

    @Test func failedPlanCanBeRetried() async {
        backend.fails = true
        await trip.plan(to: motala)
        #expect(trip.problem != nil && trip.routes.isEmpty)
        backend.fails = false
        await trip.retryPlan()
        #expect(trip.problem == nil && trip.routes.count == 1)
    }

    @Test func stopThatFailsWhilePlanningIsRemoved() async throws {
        await trip.plan(to: motala)
        try await wait { !trip.places.isEmpty }
        backend.fails = true
        await trip.toggleStop(try #require(trip.places.first))
        #expect(trip.stops == [motala])
        #expect(trip.routes.count == 1 && trip.problem != nil)
    }

    @Test func failedStopIsRolledBack() async throws {
        await trip.plan(to: motala)
        try await wait { !trip.places.isEmpty }
        trip.startTrip()
        backend.fails = true
        let candidate = try #require(trip.places.first)
        await trip.add(candidate)
        #expect(trip.stops == [motala])
        #expect(trip.problem == .noRoute)
    }

    @Test func exploringTurnsIntoATripWhenAPlaceIsChosen() async throws {
        trip.startExploring()
        backend.drive()
        #expect(trip.guidance == nil)
        try await wait { trip.suggestion != nil }
        await trip.acceptSuggestion()
        #expect(trip.phase == .driving)
        #expect(backend.started == 1)
        #expect(trip.stops.count == 1)
    }

    @Test func suggestionsWaitWhileTheAppIsHidden() async throws {
        await trip.plan(to: motala)
        trip.isOnScreen = { false }
        trip.startTrip()
        backend.drive()
        try await Task.sleep(for: .seconds(2.5))
        #expect(trip.suggestion == nil)
        trip.isOnScreen = { true }
        try await wait { trip.suggestion != nil }
    }

    @Test func parkingNearTheDestinationEndsTheTripUnlessTheCarDrivesOn() async throws {
        func move(_ speed: Double) {
            let near = Coordinate(latitude: motala.coordinate.latitude - 0.0006, longitude: motala.coordinate.longitude)
            backend.onEvent?(.vehicle(Vehicle(coordinate: near, course: 10, speed: speed)))
        }
        await trip.plan(to: motala)
        trip.startTrip()
        move(10); move(0)
        #expect(trip.phase == .driving)
        try await Task.sleep(for: .seconds(8.2))
        move(0)
        #expect(trip.phase == .arrived)
        move(10)
        #expect(trip.phase == .driving, "it was only a stop on the way")
        move(0)
        try await Task.sleep(for: .seconds(8.2))
        move(0)
        #expect(trip.phase == .arrived)
        backend.onEvent?(.arrived)
        move(10)
        #expect(trip.phase == .arrived, "the engine has confirmed it")
    }

    @Test func arrivalAndNewTrip() async throws {
        await trip.plan(to: motala)
        trip.startTrip()
        backend.onEvent?(.arrived)
        #expect(trip.phase == .arrived)
        #expect(trip.destination?.name == "Motala")
        trip.endTrip()
        #expect(trip.phase == .home)
        #expect(trip.stops.isEmpty && backend.stopped == 1)
    }
}

/// Road information under the test's control: a serious accident between Alvastra and Vadstena.
private final class FakeRoadSource: RoadSource, @unchecked Sendable {
    var failing: Set<RoadFeed> = []

    func saved(_ feed: RoadFeed) async -> (data: Data, date: Date)? { nil }
    func fetch(_ feed: RoadFeed) async throws -> Data {
        if failing.contains(feed) { throw URLError(.notConnectedToInternet) }
        let now = Date.now.formatted(.iso8601)
        // A stretch of the road used in the tests, between its third and fourth points.
        let line = "LINESTRING (14.715 58.345, 14.888 58.446)"
        let (type, item) = switch feed {
        case .weather: ("WeatherMeasurepoint", #"{"Id":"1","Geometry":{"WGS84":"POINT (14.672 58.290)"},"Observation":{"Sample":"\#(now)","Surface":{"Temperature":{"Value":-2}}}}"#)
        case .incidents: ("Situation", #"{"Id":"1","Deviation":[{"MessageCode":"Olycka","MessageTypeValue":"Accident","MessageCodeValue":"accident","SeverityCode":5,"StartTime":"\#(now)","Geometry":{"Line":{"WGS84":"\#(line)"}}}]}"#)
        case .conditions: ("RoadCondition", #"{"Id":"1","ConditionCode":1}"#)
        case .stretchLines: ("RoadCondition", #"{"Id":"1","Geometry":{"WGS84":"LINESTRING (14.672 58.290, 14.715 58.345, 14.888 58.446)"}}"#)
        case .cameras: ("Camera", "")
        case .speedCameras: ("TrafficSafetyCamera", #"{"Id":"1","Bearing":200,"Geometry":{"WGS84":"POINT (14.672 58.290)"}}"#)
        case .warnings: ("", "")
        case .restAreas: ("Parking", #"{"Id":"1","Name":"Omberg","OpenStatus":"open","Geometry":{"WGS84":"POINT (14.7152 58.3450)"},"Equipment":[{"Type":"toilet"}]}"#)
        case .ferries: ("FerryRoute", #"{"Id":7,"Name":"Testleden","Geometry":{"WGS84":"POINT (14.888 58.446)"}}"#)
        case .departures: ("FerryAnnouncement", #"{"Id":1,"DepartureTime":"\#(Date.now.addingTimeInterval(3_600).formatted(.iso8601))","FromHarbor":{"Name":"A"},"ToHarbor":{"Name":"B"},"Route":{"Id":7}}"#)
        }
        return Data((feed == .warnings ? "[]" : #"{"RESPONSE":{"RESULT":[{"\#(type)":[\#(item)]}]}}"#).utf8)
    }
}

@MainActor @Suite(.serialized) struct RoadTests {
    private let backend = FakeBackend()
    private let source = FakeRoadSource()
    private let settings: AppSettings
    private let trip: TripModel
    private let motala = Stop(name: "Motala", coordinate: Coordinate(latitude: 58.538, longitude: 15.036))
    private var road: RoadModel { trip.road }

    init() {
        let store = UserDefaults(suiteName: "roadTests")!
        store.removePersistentDomain(forName: "roadTests")
        store.set(false, forKey: "voice")
        settings = AppSettings(store: store)
        trip = TripModel(backend: backend, settings: settings, database: Bundle.main.url(forResource: "places", withExtension: "sqlite"), road: RoadModel(source: source))
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        try #require(condition())
    }

    @Test func thePlanShowsWhatIsOnTheRoad() async throws {
        await trip.plan(to: motala)
        try await wait { !road.overview.incidents.isEmpty && !road.overview.weather.isEmpty && !road.overview.speedCameras.isEmpty }
        #expect(road.missing.isEmpty && !road.isLoading && road.updatedAt != nil)
        trip.cancelPlan()
        #expect(road.overview.incidents.isEmpty)
    }

    @Test func missingInformationIsToldAndNeverLooksLikeAClearRoad() async throws {
        source.failing = [.incidents]
        await trip.plan(to: motala)
        try await wait { !road.isLoading }
        #expect(road.missing == [.incidents])
        #expect(!road.overview.weather.isEmpty)
        #expect(road.updatedAt == nil)
    }

    @Test func aNewPlanAsksAgainAtOnce() async throws {
        source.failing = Set(RoadFeed.allCases)
        await trip.plan(to: motala)
        try await wait { !road.isLoading && road.missing == Set(RoadFeed.allCases.filter(\.isAboutSafety)) }
        trip.cancelPlan()
        source.failing = []
        await trip.plan(to: motala)
        try await wait { !road.overview.incidents.isEmpty && road.missing.isEmpty }
    }

    @Test func anAccidentAheadGoesBeforeAPlace() async throws {
        await trip.plan(to: motala)
        settings.roadWarnings = false
        trip.startTrip()
        backend.drive()
        try await wait { !road.overview.incidents.isEmpty }
        try await wait { trip.suggestion != nil }
        #expect(road.notice == nil && road.weather?.weather.roadTemperature == -2)
        #expect(road.notice == nil)
        settings.roadWarnings = true
        backend.drive(traveled: 3_000)
        try await wait { road.notice != nil }
        try await wait { trip.suggestion == nil }
        road.dismissNotice()
        #expect(road.notice == nil)
    }

    @Test func anAccidentWaitsWhileTheAppIsHidden() async throws {
        await trip.plan(to: motala)
        trip.isOnScreen = { false }
        trip.startTrip()
        backend.drive()
        try await wait { !road.overview.incidents.isEmpty && road.weather != nil }
        try await Task.sleep(for: .seconds(2))
        #expect(road.notice == nil)
        trip.isOnScreen = { true }
        try await wait { road.notice != nil }
    }

    @Test func picturesAreShownAtEveryCameraUnlessChosenOtherwise() {
        #expect(settings.cameraPictures == .always)
        settings.cameraPictures = .whenNeeded
        #expect(AppSettings(store: UserDefaults(suiteName: "roadTests")!).cameraPictures == .whenNeeded)
    }

    @Test func nothingIsShownRightBeforeATurn() async throws {
        await trip.plan(to: motala)
        trip.startTrip()
        try await wait { !road.overview.incidents.isEmpty }
        backend.drive(timeToTurn: 10)
        try await wait { road.weather != nil }
        try await Task.sleep(for: .seconds(2))
        #expect(road.notice == nil)
    }

    @Test func speedCamerasAreShownWhenClose() async throws {
        await trip.plan(to: motala)
        trip.startTrip()
        try await wait { !road.overview.speedCameras.isEmpty }
        let camera = road.overview.speedCameras[0].start
        backend.drive(traveled: camera - 400, timeToTurn: 10)
        try await wait { road.speedCamera != nil }
        #expect(abs(road.speedCamera!.distance - 400) < 30)
        settings.speedCameraWarnings = false
        try await wait { road.speedCamera == nil }
    }

    @Test func drivingTooFastTowardsASpeedCameraIsSignalled() async throws {
        #expect(settings.speedSignal)
        // The limit drops from 80 to 60 where the camera stands, at the second point.
        let path = try #require(RoutePath(coordinates: backend.path.coordinates, duration: 2_000, speedLimits: [60, 60, 80, 80]))
        let model = RoadModel(source: source)
        model.start()
        defer { model.stop() }
        model.show(path)
        try await wait { !model.overview.speedCameras.isEmpty }
        let camera = model.overview.speedCameras[0].start
        func drive(_ distance: Double, _ kmh: Double, at now: TimeInterval) -> RoadModel.Announcement? {
            let vehicle = Vehicle(coordinate: path.coordinate(at: camera - distance), course: 10, speed: kmh / 3.6, speedLimit: 80)
            return model.update(.init(vehicle: vehicle, traveled: camera - distance, pace: 20, timeToTurn: 10, isBusy: false, now: now), settings: settings)
        }
        #expect(drive(450, 75, at: 0) == .init(signal: true, text: "Fartkamera. Sänk farten till 60."))
        #expect(model.speedCamera?.limit == 60 && model.speedCamera?.isTooFast == true)
        #expect(drive(300, 62, at: 8) == nil && model.speedCamera?.isTooFast == false)
        #expect(drive(180, 75, at: 14) == .init(signal: true, text: nil))
        settings.speedSignal = false
        model.beginTrip()
        #expect(drive(450, 75, at: 100)?.signal == false)
    }

    /// A trip with the file of borders, chargers and harbors, and without places that would be suggested first.
    private func quietTrip(_ change: (inout SuggestionConfig) -> Void = { _ in }) -> TripModel {
        var config = SuggestionConfig()
        change(&config)
        settings.liveSuggestions = false
        settings.roadWarnings = false
        return TripModel(backend: backend, settings: settings, database: Bundle.main.url(forResource: "places", withExtension: "sqlite"),
                         road: RoadModel(source: source, roadside: Bundle.main.url(forResource: "roadside", withExtension: "json"), config: config), config: config)
    }

    @Test func detailsAreShownOnlyWhileDrivingAndGoAwayWhenClosed() async throws {
        await trip.plan(to: motala)
        trip.showDetails()
        #expect(!trip.showsDetails)
        trip.startTrip()
        backend.drive()
        trip.showDetails()
        #expect(trip.showsDetails && trip.times.started != nil && trip.times.expectedArrival != nil)
        trip.hideDetails()
        #expect(!trip.showsDetails)
    }

    @Test func aStopTheDriverChoseIsNotADelay() async throws {
        await trip.plan(to: motala)
        trip.startTrip()
        backend.drive()
        let expected = try #require(trip.times.expectedArrival)
        await trip.toggle(Stop(name: "Omberg", coordinate: Coordinate(latitude: 58.3450, longitude: 14.7152)))
        #expect(backend.updatedStops.last?.count == 2)
        backend.onEvent?(.route(backend.path))
        backend.onEvent?(.guidance(Guidance(steps: [], stepIndex: 0, stepDistanceRemaining: 9_000, stepDurationRemaining: 600,
                                            distanceRemaining: 40_000, durationRemaining: 2_600, distanceTraveled: 0)))
        #expect(trip.times.expectedArrival == expected.addingTimeInterval(600))
        // The same button takes the stop away again.
        await trip.toggle(Stop(name: "Omberg", coordinate: Coordinate(latitude: 58.3450, longitude: 14.7152)))
        #expect(backend.updatedStops.last?.map(\.name) == ["Motala"])
    }

    @Test func aPauseIsSuggestedAfterALongDrive() async throws {
        let trip = quietTrip { $0.pauseAfter = 1; $0.pauseMinimumTimeLeft = 0 }
        backend.detour = 90
        await trip.plan(to: motala)
        trip.startTrip()
        backend.drive()
        try await wait { !trip.road.overview.restAreas.isEmpty }
        try await Task.sleep(for: .seconds(1.2))
        #expect(trip.pause == nil, "the car has not reported any time yet")
        backend.drive(traveled: 2_030)
        try await wait { trip.pause != nil }
        #expect(trip.pause?.area.item.name == "Omberg")
        await trip.acceptPause()
        #expect(trip.pause == nil && backend.updatedStops.last?.first?.name == "Rastplats Omberg")
    }

    @Test func aRestAreaThatIsHardToReachIsNotSuggested() async throws {
        let trip = quietTrip { $0.pauseAfter = 1; $0.pauseMinimumTimeLeft = 0 }
        backend.detour = 700
        await trip.plan(to: motala)
        trip.startTrip()
        backend.drive()
        try await wait { !trip.road.overview.restAreas.isEmpty }
        try await Task.sleep(for: .seconds(1.2))
        backend.drive(traveled: 2_030)
        try await Task.sleep(for: .seconds(2.5))
        #expect(trip.pause == nil)
    }

    @Test func aNewMunicipalityIsShownUnlessTurnedOff() async throws {
        let trip = quietTrip()
        await trip.plan(to: motala)
        trip.startTrip()
        backend.drive()
        try await wait { trip.road.weather != nil }
        try await Task.sleep(for: .seconds(1.2))
        #expect(trip.road.border == nil, "not where the trip starts")
        let vadstena = trip.road.overview.restAreas.isEmpty ? 25_000 : backend.path.project(Coordinate(latitude: 58.43, longitude: 14.86)).distanceAlong
        backend.drive(traveled: vadstena)
        try await wait { trip.road.border != nil }
        #expect(trip.road.border?.municipality.name == "Vadstena kommun" && trip.road.border?.entersCounty == false)
        settings.showsBorders = false
        try await wait { trip.road.border == nil }
    }

    @Test(arguments: [60.0, 0.5]) func aBorderCrossedWhileHiddenIsShownOnlyIfItWasJustNow(patience: Double) async throws {
        let trip = quietTrip { $0.borderPatience = patience }
        await trip.plan(to: motala)
        trip.startTrip()
        backend.drive()
        try await wait { trip.road.weather != nil }
        try await Task.sleep(for: .seconds(1.2))
        trip.isOnScreen = { false }
        backend.drive(traveled: backend.path.project(Coordinate(latitude: 58.43, longitude: 14.86)).distanceAlong)
        try await Task.sleep(for: .seconds(2.5))
        #expect(trip.road.border == nil, "nobody would see it")
        trip.isOnScreen = { true }
        if patience > 10 {
            try await wait { trip.road.border != nil }
            #expect(trip.road.border?.municipality.name == "Vadstena kommun")
        } else {
            try await Task.sleep(for: .seconds(2.2))
            #expect(trip.road.border == nil, "too long ago")
        }
    }

    @Test func chargersAreOnlyForElectricCars() async throws {
        let trip = quietTrip()
        await trip.plan(to: motala)
        try await wait { !trip.road.overview.restAreas.isEmpty }
        #expect(trip.road.overview.chargers.isEmpty)
        trip.cancelPlan()
        settings.electricCar = true
        await trip.plan(to: motala)
        try await wait { !trip.road.overview.chargers.isEmpty }
        #expect(trip.road.overview.chargers.allSatisfy { $0.item.kw >= 50 })
    }

    @Test func aFerryOnTheRouteIsToldWithItsDepartures() async throws {
        settings.liveSuggestions = false
        source.failing = [.incidents]
        let start = backend.path.project(Coordinate(latitude: 58.446, longitude: 14.888)).distanceAlong
        backend.path.ferries = [start...(start + 1_500)]
        await trip.plan(to: motala)
        try await wait { road.overview.ferries.first?.item.departures.count == 1 }
        #expect(!road.missing.contains(.departures))
        trip.startTrip()
        backend.drive(traveled: start - 6_000)
        try await wait { road.notice != nil }
        guard case .ferry(let ferry) = road.notice else { Issue.record("\(String(describing: road.notice))"); return }
        #expect(ferry.item.ferry?.name == "Testleden")
    }

    @Test func aHiddenAppNotifiesOnceWhenAskedTo() async throws {
        settings.notifications = true
        var sent: [String] = []
        road.notifier.deliver = { id, _, text in sent.append(id + text) }
        await trip.plan(to: motala)
        trip.isOnScreen = { false }
        trip.startTrip()
        backend.drive()
        try await wait { !sent.isEmpty }
        try await Task.sleep(for: .seconds(1.5))
        #expect(sent.count == 1 && road.notifier.hasSent)
        trip.isOnScreen = { true }
        try await wait { !road.notifier.hasSent }
    }

    @Test func withoutADestinationTheRoadAheadIsFollowed() async throws {
        trip.startExploring()
        let start = Coordinate(latitude: 58.345, longitude: 14.715), end = Coordinate(latitude: 58.446, longitude: 14.888)
        backend.onEvent?(.vehicle(Vehicle(coordinate: Coordinate(latitude: 58.3175, longitude: 14.6935), course: 22, speed: 22)))
        try await wait { road.notice != nil }
        #expect(road.overview.incidents.count == 1)
        #expect(abs(road.overview.incidents[0].start - 3_300) < 400)
        // Driving the other way, the accident is behind.
        backend.onEvent?(.vehicle(Vehicle(coordinate: start, course: end.bearing(to: start), speed: 22)))
        road.dismissNotice()
        try await wait { road.overview.incidents.isEmpty }
    }
}

@MainActor @Suite(.serialized) struct RecentDestinationTests {
    private let store: UserDefaults
    private let vadstena = Stop(name: "Vadstena", detail: "Östergötland", coordinate: Coordinate(latitude: 58.446, longitude: 14.888))
    private let motala = Stop(name: "Motala", coordinate: Coordinate(latitude: 58.538, longitude: 15.036))

    init() {
        store = UserDefaults(suiteName: "recent-tests")!
        store.removePersistentDomain(forName: "recent-tests")
        store.set(false, forKey: "voice")
    }

    @Test func newestFirstOnceEachAndSaved() {
        let recents = RecentDestinations(store: store)
        recents.add(vadstena)
        recents.add(motala)
        recents.add(Stop(name: "Vadstena", coordinate: Coordinate(latitude: 58.4461, longitude: 14.888)))
        #expect(recents.stops.map(\.name) == ["Vadstena", "Motala"])
        // The same name in another place is another destination.
        recents.add(Stop(name: "Motala", coordinate: Coordinate(latitude: 59, longitude: 15)))
        #expect(recents.stops.count == 3)
        #expect(RecentDestinations(store: store).stops == recents.stops)
        recents.remove(recents.stops[0])
        #expect(RecentDestinations(store: store).stops.map(\.name) == ["Vadstena", "Motala"])
        for index in 0..<30 { recents.add(Stop(name: "Mål \(index)", coordinate: motala.coordinate)) }
        #expect(recents.stops.count == RecentDestinations.limit)
        recents.clear()
        #expect(RecentDestinations(store: store).stops.isEmpty)
    }

    @Test func matchesNameAndAddress() {
        let recents = RecentDestinations(store: store)
        recents.add(vadstena)
        recents.add(motala)
        #expect(recents.matching("vad öster").map(\.name) == ["Vadstena"])
        #expect(recents.matching("vad motala").isEmpty)
    }

    @Test func plannedTripsAndPlacesDrivenToAreRemembered() async throws {
        let backend = FakeBackend(), settings = AppSettings(store: store)
        let trip = TripModel(backend: backend, settings: settings, database: Bundle.main.url(forResource: "places", withExtension: "sqlite"))
        await trip.plan(to: motala)
        let place = try #require(await firstPlace(of: trip))
        await trip.toggleStop(place)
        #expect(settings.recents.stops.map(\.name) == ["Motala"])
        trip.cancelPlan()
        trip.startExploring()
        await trip.add(place)
        #expect(settings.recents.stops.map(\.name) == [place.place.name, "Motala"])
    }

    @Test func contactNamesAreNotSentToNavigation() {
        let contact = Stop(name: "Anna Exempel", detail: "Storgatan 1, Motala", coordinate: motala.coordinate, isContact: true)
        #expect(contact.publicName == "Storgatan 1, Motala")
        #expect(motala.publicName == "Motala")
    }

    @Test func contactsWithoutAnAddressAreShownOnlyWhenNoneHasOne() {
        let anna = ContactHit(id: "1", name: "Anna Exempel", address: PostalAddress(street: "Storgatan 1", postcode: "", city: "Motala"))
        let noAddress = ContactHit(id: "2", name: "Anna Utan")
        #expect(ContactBook.choose([noAddress, anna]) == [anna])
        #expect(ContactBook.choose([noAddress]) == [noAddress])
    }

    private func firstPlace(of trip: TripModel) async -> PlaceCandidate? {
        for _ in 0..<100 where trip.places.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
        return trip.places.first
    }
}

@MainActor @Suite(.serialized) struct TripLogTests {
    private let folder = URL.temporaryDirectory.appending(path: "trip-log-tests-\(UUID().uuidString)")

    private func lines() throws -> [[String: Any]] {
        let name = try #require(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted().last)
        return try String(contentsOf: folder.appending(path: name), encoding: .utf8).split(separator: "\n")
            .map { try #require(try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }
    }

    @Test func aTripBecomesOneFileWithEveryEvent() throws {
        let log = TripLog(folder: folder)
        log.write("early")  // no trip yet
        log.phaseChanged(to: "planning", settings: ["voice": true])
        log.write("pos", ["lat": 58.5, "road": nil])
        log.phaseChanged(to: "driving", settings: [:])
        log.phaseChanged(to: "home", settings: [:])
        log.write("late")
        log.finishWriting()
        let lines = try lines(), events = lines.compactMap { $0["e"] as? String }
        #expect(events.first == "start" && events.filter { $0 == "phase" }.count == 3)
        #expect(events.contains("health") && !events.contains("early") && !events.contains("late"))
        let position = try #require(lines.first { $0["e"] as? String == "pos" })
        #expect(position["lat"] as? Double == 58.5 && position["road"] == nil)
        #expect(!log.isOpen)
        try FileManager.default.removeItem(at: folder)
    }

    @Test func oldTripsAreRemoved() throws {
        let log = TripLog(folder: folder)
        for index in 10..<50 { try Data().write(to: folder.appending(path: "trip-2020-01-\(index).jsonl")) }
        log.phaseChanged(to: "exploring", settings: [:])
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(files.count == 30 && files.first == "trip-2020-01-21.jsonl")
        log.phaseChanged(to: "home", settings: [:])
        try FileManager.default.removeItem(at: folder)
    }

    @Test func errorsAreLoggedWithoutTheirAddress() {
        let error = URLError(.timedOut, userInfo: [NSURLErrorFailingURLStringErrorKey: "https://example.com?access_token=secret"])
        #expect(TripLog.code(error) == "NSURLErrorDomain -1001")
    }
}
