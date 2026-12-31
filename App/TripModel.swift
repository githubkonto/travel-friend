import Foundation
import Observation
import TravelCore
import UIKit

/// Holds the trip from choosing a destination to arriving, and decides what the screens show.
@MainActor @Observable
final class TripModel {
    enum Phase: Equatable { case home, planning, driving, exploring, arrived }
    enum Problem: Equatable { case noPosition, noRoute, noPlaces }

    private(set) var phase = Phase.home {
        didSet { if phase != oldValue { TripLog.shared?.phaseChanged(to: "\(phase)", settings: settings.logged) } }
    }
    private(set) var vehicle: Vehicle?
    private(set) var guidance: Guidance?
    /// The whole trip, also across new routes.
    private(set) var progress = TripProgress()
    private(set) var times = TripTimes()
    /// How the trip has gone, for a few seconds after the trip bar was held.
    private(set) var showsDetails = false
    /// A rest area for a pause, and how long the car has been driven without one.
    private(set) var pause: (area: OnRoad<RestArea>, drivenFor: TimeInterval)?
    private(set) var routes: [RouteOption] = []
    private(set) var selectedRoute = 0
    private(set) var isLoading = false
    private(set) var stops: [Stop] = []
    private(set) var suggestion: PlaceCandidate?
    /// Before the trip: the best places along the route. While driving: what lies ahead, for the map and list.
    private(set) var places: [PlaceCandidate] = []
    /// The car has left the route and there is no new one yet, usually because there is no connection.
    private(set) var isOffRoute = false
    var problem: Problem?
    /// Set by "Jag är passagerare", for the rest of the trip.
    var isPassenger = false

    let settings: AppSettings
    private let backend: any NavigationBackend
    let road: RoadModel
    /// Replaced in tests.
    @ObservationIgnored var isOnScreen = { UIApplication.shared.applicationState != .background }
    /// The time that decides which places are open.
    @ObservationIgnored var clock: @Sendable () -> Date = { .now }
    @ObservationIgnored private let speech = SpeechService()
    @ObservationIgnored private let store: PlaceStore?
    @ObservationIgnored private var scheduler = SuggestionScheduler()
    @ObservationIgnored private var arrival = ArrivalDetector()
    @ObservationIgnored private var isParked = false
    @ObservationIgnored private let config: SuggestionConfig
    @ObservationIgnored private var pauseAdvisor = PauseAdvisor()
    @ObservationIgnored private var pauseShownAt: TimeInterval = 0
    @ObservationIgnored private var pauseCheck: Task<Void, Never>?
    /// Rest areas that take too long to reach, often because they are for the other direction.
    @ObservationIgnored private var rejectedAreas: Set<String> = []
    @ObservationIgnored private var hidingDetails: Task<Void, Never>?
    /// The time left before a stop was added, until the new route tells how much longer it takes.
    @ObservationIgnored private var detourBase: TimeInterval?
    @ObservationIgnored private var hasDetourRoute = false
    @ObservationIgnored private var candidates: [PlaceCandidate] = []
    @ObservationIgnored private var path: RoutePath?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var planSearch: Task<Void, Never>?
    /// Runs beside the ticker, so a slow connection never delays when a suggestion is shown or taken away.
    @ObservationIgnored private var confirming: Task<Void, Never>?
    /// Detours confirmed by the router during this trip. nil means it could not answer.
    @ObservationIgnored private var confirmedDetours: [Int64: TimeInterval?] = [:]
    @ObservationIgnored private var loggedAt: TimeInterval = 0
    @ObservationIgnored private var offRouteSince: TimeInterval?
    @ObservationIgnored private var rerouteEnded: TimeInterval?
    /// Changes when a trip starts or ends, so late answers for an old trip are ignored.
    @ObservationIgnored private var trip = 0

    init(backend: any NavigationBackend, settings: AppSettings, database: URL?, road: RoadModel = RoadModel(source: nil), config: SuggestionConfig = .init()) {
        self.config = config
        pauseAdvisor = PauseAdvisor(config: config)
        self.backend = backend
        self.road = road
        self.settings = settings
        store = database.flatMap { try? PlaceStore(url: $0) }
        if store == nil { problem = .noPlaces }
        backend.onEvent = { [weak self] in self?.handle($0) }
    }

    var destination: Stop? { stops.last }
    var isMoving: Bool { (vehicle?.speed ?? 0) > 1.5 }
    /// Reading long texts is for passengers, or when the car stands still.
    var mayReadDetails: Bool { !(phase == .driving || phase == .exploring) || !isMoving || isPassenger }

    /// What is left to pass on the trip, for the overview.
    var marks: [TripMark] {
        guard let path else { return [] }
        return progress.marks(stops: stops.dropLast().map { ($0.name, path.project($0.coordinate).distanceAlong) }, overview: road.overview)
    }

    func changeOverview() {
        settings.tripOverview = settings.tripOverview.next
        TripLog.write("overview", ["shows": settings.tripOverview.rawValue])
    }

    func showDetails() {
        guard phase == .driving else { return }
        showsDetails = true
        TripLog.write("details", ["moving": TripLog.rounded(times.moving), "standing": TripLog.rounded(times.standing),
                                  "late": arrivalTime.flatMap(times.delay).map { TripLog.rounded($0) }])
        hidingDetails?.cancel()
        hidingDetails = Task {
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { showsDetails = false }
        }
    }

    func hideDetails() {
        hidingDetails?.cancel()
        showsDetails = false
    }

    /// When the car is expected at the destination.
    var arrivalTime: Date? { guidance.map { .now.addingTimeInterval($0.durationRemaining) } }

    // MARK: Before the trip

    func plan(to destination: Stop) async {
        stops = [destination]
        settings.recents.add(destination)
        phase = .planning
        road.showsChargers = settings.electricCar
        road.start()
        await replan()
    }

    func retryPlan() async { await replan() }

    func selectRoute(_ id: Int) async {
        selectedRoute = id
        await backend.selectRoute(id)
        findPlacesForPlan()
    }

    func isAdded(_ place: Place) -> Bool { stops.contains { $0.placeID == place.id } }
    func isAdded(_ stop: Stop) -> Bool { stops.contains { $0.isSamePlace(as: stop) } }

    func toggleStop(_ candidate: PlaceCandidate) async { await toggle(Stop(candidate)) }

    /// Adds a stop to the plan or the ongoing trip, or takes it away again.
    func toggle(_ stop: Stop) async {
        let changed = isAdded(stop) ? stops.filter { !$0.isSamePlace(as: stop) } : inserting(stop)
        guard phase == .planning else { return await change(to: changed) }
        let previous = stops
        stops = changed
        if await !replan(keepPlaces: true) { stops = previous }
    }

    func cancelPlan() {
        backend.clearPlan()
        resetTrip()
        phase = .home
    }

    private func inserting(_ stop: Stop) -> [Stop] {
        var stops = stops
        // Keep stops in driving order: before the first stop that lies further along the route.
        let along = path.map { path in { (c: Coordinate) in path.project(c).distanceAlong } }
        let index = along.flatMap { along in stops.dropLast().firstIndex { along($0.coordinate) > along(stop.coordinate) } }
        stops.insert(stop, at: index ?? max(0, stops.count - 1))
        return stops
    }

    /// Returns false when no route was found.
    @discardableResult
    private func replan(keepPlaces: Bool = false) async -> Bool {
        trip += 1
        let current = trip
        isLoading = true
        problem = nil
        defer { if current == trip { isLoading = false } }
        do {
            let asked = ContinuousClock.now
            let found = try await backend.planRoutes(to: stops)
            guard current == trip else { return true }
            TripLog.write("planned", ["ms": TripLog.milliseconds(since: asked), "stops": stops.count,
                                      "km": found.map { TripLog.rounded($0.distance / 1000, 1) }, "min": found.map { TripLog.rounded($0.duration / 60) }])
            guard !found.isEmpty else { throw NavigationFailure.noRoute }
            routes = found
            selectedRoute = 0
            if !keepPlaces || path == nil { findPlacesForPlan() }
            return true
        } catch {
            guard current == trip else { return true }
            TripLog.write("planFailed", ["error": TripLog.code(error)])
            problem = (error as? NavigationFailure) == .noPosition ? .noPosition : .noRoute
            return false
        }
    }

    private func findPlacesForPlan() {
        planSearch?.cancel()
        guard let store, routes.indices.contains(selectedRoute) else { return }
        let route = routes[selectedRoute], categories = settings.categories, fastFood = settings.fastFood, start = clock(), ranker = SuggestionRanker(config: config)
        path = route.path
        road.show(route.path)
        places = []
        planSearch = Task {
            let best = await Task.detached(priority: .userInitiated) {
                let found = try? CorridorSearch(store: store).candidates(along: route.path, from: ranker.config.skippedAtStart, minimumScore: ranker.config.minimumListScore, categories: categories, fastFood: fastFood, now: start)
                return ranker.top(20, of: found ?? []).map { candidate in
                    var candidate = candidate
                    candidate.distanceAhead += ranker.config.skippedAtStart
                    return candidate
                }
            }.value
            guard !Task.isCancelled else { return }
            places = best
            // Ask the router only about the most attractive places; the rest keep "ca".
            for candidate in best.sorted(by: { ranker.value(of: $0) > ranker.value(of: $1) }).prefix(5) {
                guard let detour = await exactDetour(candidate, baseline: route.duration), !Task.isCancelled else { continue }
                setDetour(detour, for: candidate.id)
            }
        }
    }

    // MARK: Driving

    func startTrip() {
        do { try backend.startGuidance() } catch { problem = .noRoute; return }
        phase = .driving
        beginLiveSuggestions()
    }

    func startExploring() {
        resetTrip()
        backend.startFreeDrive()
        phase = .exploring
        beginLiveSuggestions()
    }

    func endTrip() {
        backend.stop()
        resetTrip()
        phase = .home
    }

    func acceptSuggestion() async {
        guard let accepted = suggestion else { return }
        TripLog.write("accepted", ["id": accepted.id])
        dismissSuggestion()
        await add(accepted)
    }

    /// Adds a stop to the trip, or drives there when there is no trip.
    func add(_ candidate: PlaceCandidate) async { await change(to: inserting(Stop(candidate))) }

    private func change(to changed: [Stop]) async {
        guard !changed.isEmpty else { return }
        let current = trip
        let previous = stops
        stops = changed
        isLoading = true
        defer { if current == trip { isLoading = false } }
        do {
            if phase == .exploring {
                _ = try await backend.planRoutes(to: stops)
                guard current == trip else { return }
                try backend.startGuidance()
                phase = .driving
                if let destination { settings.recents.add(destination) }
            } else {
                detourBase = guidance?.durationRemaining
                hasDetourRoute = false
                try await backend.updateStops(stops)
            }
        } catch {
            guard current == trip else { return }
            detourBase = nil
            TripLog.write("addFailed", ["error": TripLog.code(error)])
            stops = previous
            problem = .noRoute
        }
    }

    func dismissSuggestion() {
        TripLog.write("suggestionClosed", ["id": suggestion?.id])
        scheduler.resolve(now: now)
        suggestion = nil
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func handle(_ event: NavigationEvent) {
        switch event {
        case .vehicle(let vehicle):
            self.vehicle = vehicle
            log(vehicle)
            if phase == .driving { times.update(now: .now, speed: vehicle.speed) }
            updateArrival(vehicle)
        case .guidance(let guidance):
            guard phase == .driving else { return }
            self.guidance = guidance
            progress.update(traveled: guidance.distanceTraveled, remaining: guidance.distanceRemaining)
            times.expect(.now.addingTimeInterval(guidance.durationRemaining))
            if hasDetourRoute, let base = detourBase {
                times.addDetour(guidance.durationRemaining - base)
                detourBase = nil
            }
        case .route(let path):
            TripLog.write("route", ["km": TripLog.rounded(path.length / 1000, 1), "offRouteFor": offRouteSince.map { TripLog.rounded(now - $0, 1) },
                                    "limitsKnown": path.speedLimits.isEmpty ? 0 : TripLog.rounded(Double(path.speedLimits.count { $0 != nil }) / Double(path.speedLimits.count), 2)])
            self.path = path
            progress.changeRoute()
            hasDetourRoute = detourBase != nil
            road.show(path)
            backOnRoute()
        case .rerouting(true):
            if offRouteSince == nil { TripLog.write("offRoute") }
            offRouteSince = offRouteSince ?? now
            rerouteEnded = nil
        case .rerouting(false): rerouteEnded = now
        case .spoken(let text): if settings.voice, phase != .arrived { speech.sayTurn(text) }
        case .reachedStop:
            TripLog.write("reachedStop")
            if phase == .driving, stops.count > 1 { stops.removeFirst() }
        case .arrived:
            arrival.reset(); isParked = false
            if phase == .driving { arrive() }
        }
    }

    private func arrive() {
        ticker?.cancel()
        suggestion = nil
        pause = nil
        hideDetails()
        road.stop()
        phase = .arrived
    }

    /// Parking near the destination also counts as arriving. If the car drives on, the trip goes on.
    private func updateArrival(_ vehicle: Vehicle) {
        guard phase == .driving || isParked, stops.count == 1, let destination else { return }
        let wasThere = isParked
        isParked = arrival.update(now: now, speed: vehicle.speed, distance: vehicle.coordinate.distance(to: destination.coordinate))
        if isParked, phase == .driving {
            TripLog.write("parked", ["m": TripLog.rounded(vehicle.coordinate.distance(to: destination.coordinate))])
            arrive()
        } else if wasThere, !isParked {
            phase = .driving
            road.start()
            if let path { road.show(path) }
            startTicker()
        }
    }

    private func log(_ vehicle: Vehicle) {
        guard TripLog.shared?.isOpen == true, now - loggedAt >= 0.9 else { return }
        loggedAt = now
        TripLog.write("pos", ["lat": TripLog.rounded(vehicle.coordinate.latitude, 5), "lon": TripLog.rounded(vehicle.coordinate.longitude, 5),
                              "kmh": TripLog.rounded(vehicle.speed * 3.6), "course": vehicle.course.map { TripLog.rounded($0) },
                              "acc": vehicle.accuracy.map { TripLog.rounded($0) }, "limit": vehicle.speedLimit, "road": vehicle.roadName])
    }

    private func logGuidance() {
        guard phase == .driving, let guidance else { return }
        TripLog.write("nav", ["step": guidance.stepIndex, "turnM": TripLog.rounded(guidance.stepDistanceRemaining), "turnS": TripLog.rounded(guidance.stepDurationRemaining),
                              "leftKm": TripLog.rounded(guidance.distanceRemaining / 1000, 1), "leftS": TripLog.rounded(guidance.durationRemaining),
                              "goneKm": TripLog.rounded(guidance.distanceTraveled / 1000, 2)])
    }

    private func resetTrip() {
        trip += 1
        ticker?.cancel()
        planSearch?.cancel()
        confirming?.cancel()
        confirming = nil
        backOnRoute()
        speech.silence()
        road.stop()
        scheduler.reset()
        arrival.reset(); isParked = false
        stops = []; routes = []; places = []; candidates = []
        guidance = nil; suggestion = nil; path = nil; problem = nil
        progress = TripProgress()
        times = TripTimes(config: config)
        hideDetails()
        pause = nil; pauseCheck?.cancel(); pauseCheck = nil
        pauseAdvisor = PauseAdvisor(config: config); rejectedAreas = []
        detourBase = nil
        isPassenger = false
        isLoading = false
        confirmedDetours = [:]
    }

    private func backOnRoute() {
        offRouteSince = nil
        rerouteEnded = nil
        if isOffRoute { isOffRoute = false }
    }

    /// Most new routes come within a second or two and need no message. When the attempts stop, the car has found its way back.
    private func updateOffRoute() {
        if let rerouteEnded, now - rerouteEnded > 5 { backOnRoute() }
        if let offRouteSince, now - offRouteSince > 4, !isOffRoute { isOffRoute = true }
    }

    private func beginLiveSuggestions() {
        planSearch?.cancel()
        scheduler.reset()
        road.showsChargers = settings.electricCar
        road.start()
        road.beginTrip()
        startTicker()
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task {
            var second = 0
            while !Task.isCancelled {
                if second % 5 == 0 {
                    logGuidance()
                    if phase == .exploring, let vehicle { road.follow(vehicle) }
                    await refreshCandidates()
                }
                updateOffRoute()
                updateRoad()
                updateSuggestion()
                updatePause()
                second += 1
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func refreshCandidates() async {
        guard let store, let vehicle else { return }
        let current = trip, categories = settings.categories, fastFood = settings.fastFood, time = clock(), minimum = config.minimumListScore
        let added = Set(stops.compactMap(\.placeID))
        let route = phase == .driving ? path : nil, traveled = guidance?.distanceTraveled ?? 0
        let found = await Task.detached(priority: .utility) { () -> [PlaceCandidate] in
            if let route {
                return (try? CorridorSearch(store: store).candidates(along: route, from: traveled, lookahead: max(vehicle.speed, 14) * 900,
                                                                     width: 8_000, minimumScore: minimum, categories: categories, fastFood: fastFood, now: time)) ?? []
            }
            guard let course = vehicle.course else { return [] }
            return (try? AheadSearch(store: store).candidates(from: vehicle.coordinate, course: course, speed: vehicle.speed,
                                                              minimumScore: minimum, categories: categories, fastFood: fastFood, now: time)) ?? []
        }.value
        guard current == trip, !Task.isCancelled else { return }
        candidates = found.filter { !added.contains($0.id) }.map(withConfirmedDetour)
        let ranker = SuggestionRanker(config: config)
        places = ranker.top(12, of: candidates)
        // The list shows more food than is suggested while driving.
        candidates = ranker.withoutOutshoneFood(candidates)
        let upcoming = ranker.top(3, of: candidates.filter {
            $0.timeAhead <= config.earliestNotice + 120 && $0.timeAhead >= config.latestNotice
                && ranker.isWorthwhileLive($0)
        })
        Task(priority: .utility) { await PictureLoader.prefetch(upcoming.map(\.place)) }
        guard confirming == nil, phase == .driving else { return }
        confirming = Task {
            await confirmDetours(upcoming)
            if current == trip { confirming = nil }
        }
    }

    /// Asks the router before a place is suggested, since a road can be much longer than the straight line.
    private func confirmDetours(_ upcoming: [PlaceCandidate]) async {
        let current = trip
        for candidate in upcoming where confirmedDetours[candidate.id] == nil {
            guard phase == .driving, let baseline = guidance?.durationRemaining else { return }
            let detour = await exactDetour(candidate, baseline: baseline)
            guard current == trip else { return }
            confirmedDetours.updateValue(detour, forKey: candidate.id)
            candidates = candidates.map(withConfirmedDetour)
        }
    }

    private func withConfirmedDetour(_ candidate: PlaceCandidate) -> PlaceCandidate {
        guard let answer = confirmedDetours[candidate.id], let detour = answer else { return candidate }
        var candidate = candidate
        candidate.detour = detour
        candidate.detourIsExact = true
        return candidate
    }

    /// Seconds to the next turn, or nil when there is none.
    private var timeToTurn: TimeInterval? { phase == .driving ? guidance?.stepDurationRemaining : nil }

    private func updateRoad() {
        guard let vehicle, phase == .exploring || guidance != nil else { return }
        let pace = guidance.map { $0.distanceRemaining / max($0.durationRemaining, 1) } ?? max(vehicle.speed, 14)
        let announcement = road.update(.init(vehicle: vehicle, traveled: guidance?.distanceTraveled, pace: pace, timeToTurn: isOffRoute ? 0 : timeToTurn,
                                             isBusy: suggestion != nil || pause != nil, isOnScreen: isOnScreen(), now: now), settings: settings)
        guard let announcement else { return }
        let text = settings.voice && settings.spokenWarnings ? announcement.text : nil
        if announcement.signal { speech.signal(then: text) } else if let text { speech.sayWarning(text) }
    }

    private func updateSuggestion() {
        guard settings.liveSuggestions else {
            if suggestion != nil { dismissSuggestion() }
            return
        }
        // Until the first guidance update we do not know how close the next turn is.
        if phase == .driving, guidance == nil { return }
        // On a trip, wait for the real detour. Without an answer, for example offline, the estimate has to do.
        let ready = phase == .driving ? candidates.filter { confirmedDetours[$0.id] != nil } : candidates
        // Off the route the driver has enough to think about, just as right before a turn.
        // A notice about the road goes first.
        let timeToTurn = isOffRoute || road.notice != nil || pause != nil ? 0 : timeToTurn
        let shown = scheduler.update(now: now, timeToTurn: timeToTurn, candidates: ready,
                                     isNoticed: isOnScreen() || (settings.spokenSuggestions && settings.voice))
        guard shown?.id != suggestion?.id else { return }
        if let suggestion { TripLog.write("suggestionExpired", ["id": suggestion.id]) }
        suggestion = shown
        guard let shown else { return }
        TripLog.write("suggested", ["id": shown.id, "name": shown.place.name, "m": TripLog.rounded(shown.distanceAhead), "s": TripLog.rounded(shown.timeAhead),
                                    "detourS": TripLog.rounded(shown.detour), "exact": shown.detourIsExact, "kind": shown.place.kind,
                                    "open": shown.opening.isOpen ? "yes" : shown.place.category == .food ? "unknown" : nil, "turnS": timeToTurn.map { TripLog.rounded($0) }])
        if settings.spokenSuggestions, settings.voice {
            speech.saySuggestion(String(localized: "Snart: \(shown.place.name)."))
        }
    }

    // MARK: Pause

    func acceptPause() async {
        guard let area = pause?.area.item else { return }
        TripLog.write("pauseAccepted")
        pause = nil
        await toggle(Stop(area))
    }

    func dismissPause() {
        TripLog.write("pauseClosed")
        pause = nil
    }

    private func updatePause() {
        if pause != nil {
            let isInTheWay = isOffRoute || road.notice?.isUrgent == true || (timeToTurn ?? .infinity) < config.turnMargin
            if isInTheWay || now - pauseShownAt >= config.displayDuration || !settings.suggestsPause { pause = nil }
            return
        }
        // With a stop on the way there is already a pause planned.
        guard settings.suggestsPause, phase == .driving, stops.count == 1, pauseCheck == nil, isPauseConvenient, let guidance else { return }
        let areas = road.overview.restAreas.filter { !rejectedAreas.contains($0.item.id) }
        guard let area = pauseAdvisor.suggestion(sincePause: times.sincePause, position: road.position, pace: road.pace, timeLeft: guidance.durationRemaining, areas: areas) else { return }
        let current = trip
        pauseCheck = Task {
            let detour = await exactDetour(Stop(area.item), baseline: guidance.durationRemaining)
            guard current == trip else { return }
            guard let detour else {
                // No connection. Try again in a while.
                try? await Task.sleep(for: .seconds(30))
                if current == trip { pauseCheck = nil }
                return
            }
            pauseCheck = nil
            guard detour <= config.maximumPauseDetour else {
                rejectedAreas.insert(area.item.id)
                TripLog.write("pauseTooFar", ["area": area.item.id, "detourS": TripLog.rounded(detour)])
                return
            }
            guard isPauseConvenient else { return }
            pauseAdvisor.advised(sincePause: times.sincePause)
            pauseShownAt = now
            pause = (area, times.sincePause)
            TripLog.write("pause", ["area": area.item.id, "drivenS": TripLog.rounded(times.sincePause), "m": TripLog.rounded(area.start - road.position), "detourS": TripLog.rounded(detour)])
        }
    }

    /// Nothing else is on screen and no turn is near.
    private var isPauseConvenient: Bool {
        isOnScreen() && suggestion == nil && road.notice == nil && !isOffRoute && !showsDetails
            && (timeToTurn ?? .infinity) >= config.turnMargin + config.displayDuration
    }

    private func exactDetour(_ candidate: PlaceCandidate, baseline: TimeInterval) async -> TimeInterval? {
        await exactDetour(Stop(candidate), baseline: baseline)
    }

    private func exactDetour(_ stop: Stop, baseline: TimeInterval) async -> TimeInterval? {
        let withStop = inserting(stop)
        guard withStop.count > 1 else { return nil }
        let asked = ContinuousClock.now
        let answer = try? await backend.travelTime(to: withStop)
        TripLog.write("detour", ["ms": TripLog.milliseconds(since: asked), "ok": answer != nil])
        guard let time = answer else { return nil }
        return max(0, time - baseline)
    }

    private func setDetour(_ detour: TimeInterval, for id: Int64) {
        guard let index = places.firstIndex(where: { $0.id == id }) else { return }
        if detour > config.maximumDetour, !isAdded(places[index].place) {
            places.remove(at: index)
            return
        }
        places[index].detour = detour
        places[index].detourIsExact = true
    }
}
