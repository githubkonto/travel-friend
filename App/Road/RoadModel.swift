import Foundation
import Observation
import TravelCore

/// Keeps road information up to date during a trip, and decides what of it is shown right now.
@MainActor @Observable
final class RoadModel {
    /// What is known along the route, or along the road ahead when there is no route.
    private(set) var overview = RoadOverview()
    /// Meters from the start of the path that `overview` describes.
    private(set) var position = 0.0
    private(set) var notice: RoadNotice?
    /// The road temperature to show, and where it was measured.
    private(set) var weather: NearbyWeather?
    /// A speed camera close ahead.
    private(set) var speedCamera: SpeedCameraWarning?
    /// Nothing is known yet, but answers are on their way.
    private(set) var isLoading = false
    /// Kinds of information that are missing or too old. The road must not be described as clear without them.
    private(set) var missing: Set<RoadFeed> = []
    private(set) var updatedAt: Date?
    /// The border the car has just crossed.
    private(set) var border: BorderWatch.Crossing?
    /// Meters per second expected over the next minutes.
    private(set) var pace = 20.0
    /// Fast chargers along the road, for electric cars.
    var showsChargers = false { didSet { if showsChargers != oldValue { useRoadside() } } }

    var isAvailable: Bool { source != nil }

    @ObservationIgnored let config: SuggestionConfig
    @ObservationIgnored private let source: (any RoadSource)?
    @ObservationIgnored private var info = RoadInfo()
    @ObservationIgnored private var fetchedAt: [RoadFeed: Date] = [:]
    @ObservationIgnored private var triedAt: [RoadFeed: Date] = [:]
    @ObservationIgnored private var path: RoutePath?
    /// Set when there is no route and the road ahead has to be worked out from where the car is.
    @ObservationIgnored private var followed: Vehicle?
    @ObservationIgnored private var scheduler = RoadNoticeScheduler()
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var matching: Task<Void, Never>?
    @ObservationIgnored private var speedWatch = SpeedCameraWatch()
    @ObservationIgnored private var borderWatch = BorderWatch()
    @ObservationIgnored private var borderSince: TimeInterval = 0
    /// Crossed while the app was hidden.
    @ObservationIgnored private var borderToShow: (crossing: BorderWatch.Crossing, since: TimeInterval)?
    @ObservationIgnored private var roadside: Roadside?
    @ObservationIgnored let notifier = RoadNotifier()

    /// - Parameter roadside: The file with borders, chargers and harbors.
    init(source: (any RoadSource)?, roadside file: URL? = nil, config: SuggestionConfig = .init()) {
        self.source = source
        self.config = config
        guard let file else { return }
        Task {
            roadside = await Task.detached(priority: .utility) { try? Roadside(Data(contentsOf: file)) }.value
            useRoadside()
        }
    }

    private func useRoadside() {
        info.chargers = showsChargers ? roadside?.chargers ?? [] : []
        info.harbors = roadside?.harbors ?? []
        if path != nil || followed != nil { rematch() }
    }

    // MARK: Trip

    /// Starts keeping the information fresh. Continues until `stop`.
    func start() {
        guard let source, updates == nil else { return }
        isLoading = updatedAt == nil
        updates = Task {
            await readSaved(from: source)
            while !Task.isCancelled {
                await refresh(from: source)
                isLoading = false
                // The departures are asked for as soon as a ferry has been found on the route.
                for _ in 0..<20 where !Task.isCancelled && !isDue(.departures, .now) { try? await Task.sleep(for: .seconds(1)) }
            }
        }
    }

    func stop() {
        updates?.cancel()
        updates = nil
        triedAt = [:]  // downloads were cut off, so a new trip asks again at once
        matching?.cancel()
        path = nil; followed = nil
        overview = RoadOverview(); position = 0
        beginTrip()
    }

    /// Forgets which notices have been shown.
    func beginTrip() {
        scheduler.reset()
        speedWatch = SpeedCameraWatch(config: config)
        borderWatch = BorderWatch(config: config)
        border = nil
        borderToShow = nil
        notice = nil; weather = nil; speedCamera = nil
        notifier.clear()
    }

    func show(_ path: RoutePath) {
        followed = nil
        match(path)
    }

    /// Without a route: looks along the road the car is on. Call every few seconds.
    func follow(_ vehicle: Vehicle) {
        guard vehicle.course != nil else { return }
        followed = vehicle
        match(nil)
    }

    func conditions(for notice: RoadNotice) -> RoadConditions? {
        if case .camera(let camera) = notice { overview.conditions[camera.id] } else { nil }
    }

    func dismissNotice() {
        TripLog.write("noticeClosed", ["key": notice?.key])
        scheduler.dismiss()
        notice = nil
    }

    // MARK: Data

    private func readSaved(from source: any RoadSource) async {
        for feed in RoadFeed.allCases where fetchedAt[feed] == nil {
            guard let saved = await source.saved(feed), Date.now.timeIntervalSince(saved.date) < feed.maximumAge else { continue }
            await apply(saved.data, feed, date: saved.date)
        }
        rematch()
    }

    private func isDue(_ feed: RoadFeed, _ now: Date) -> Bool {
        if let tried = triedAt[feed], now.timeIntervalSince(tried) < 60 { return false }
        if feed == .departures, overview.ferries.isEmpty { return false }
        guard let fetched = fetchedAt[feed] else { return true }
        let age = now.timeIntervalSince(fetched)
        // A stretch that is new since the lines were fetched. Not asked for more than daily, in case it never gets a line.
        if feed == .stretchLines, info.lacksLines, age > 24 * 3600 { return true }
        return age >= feed.refreshInterval
    }

    private func refresh(from source: any RoadSource) async {
        let now = Date.now
        for feed in RoadFeed.allCases where info.isStale(fetchedAt[feed], feed, now) { info.remove(feed) }
        let due = RoadFeed.allCases.filter { isDue($0, now) }
        for feed in due { triedAt[feed] = now }
        await withTaskGroup(of: (RoadFeed, Data?).self) { group in
            for feed in due { group.addTask { await Self.fetch(feed, from: source) } }
            for await (feed, data) in group {
                guard !Task.isCancelled, let data else { continue }
                await apply(data, feed, date: now)
                rematch()
            }
        }
        guard !Task.isCancelled else { return }
        missing = Set(RoadFeed.allCases.filter { $0.isAboutSafety && info.isStale(fetchedAt[$0], $0, .now) })
        if !due.isEmpty { rematch() }
    }

    nonisolated private static func fetch(_ feed: RoadFeed, from source: any RoadSource) async -> (RoadFeed, Data?) {
        let asked = ContinuousClock.now
        do {
            let data = try await source.fetch(feed)
            await TripLog.write("feed", ["feed": feed.rawValue, "ms": TripLog.milliseconds(since: asked), "kb": data.count / 1024])
            return (feed, data)
        } catch {
            await TripLog.write("feed", ["feed": feed.rawValue, "ms": TripLog.milliseconds(since: asked), "error": TripLog.code(error)])
            return (feed, nil)
        }
    }

    private func apply(_ data: Data, _ feed: RoadFeed, date: Date) async {
        let old = info
        let new = await Task.detached(priority: .utility) { () -> RoadInfo? in
            var info = old
            do { try info.read(data, from: feed) } catch { return nil }
            return info
        }.value
        guard let new else { return }
        info = new
        info.chargers = showsChargers ? roadside?.chargers ?? [] : []
        info.harbors = roadside?.harbors ?? []
        fetchedAt[feed] = date
        missing.remove(feed)
        updatedAt = fetchedAt[.incidents]
        if feed == .incidents { isLoading = false }
    }

    private func rematch() { match(path) }

    private func match(_ route: RoutePath?) {
        if followed == nil { path = route }
        let followed = followed
        guard followed != nil || route != nil else { return }
        matching?.cancel()
        let info = info, config = config
        matching = Task {
            let result = await Task.detached(priority: .userInitiated) { () -> (RoutePath, RoadOverview)? in
                let path = followed.flatMap { info.roadAhead(of: $0.coordinate, course: $0.course ?? 0, speed: $0.speed, config: config) } ?? route
                return path.map { ($0, RoadMatcher(path: $0, config: config).overview(of: info, at: .now)) }
            }.value
            guard !Task.isCancelled, let (path, overview) = result else { return }
            if followed != nil { position = 0 }
            self.path = path
            self.overview = overview
        }
    }

    // MARK: While driving

    struct Moment {
        var vehicle: Vehicle
        /// Meters along the route, or nil without a route.
        var traveled: Double?
        /// Meters per second expected over the next minutes.
        var pace: Double
        var timeToTurn: TimeInterval?
        /// A place is being suggested.
        var isBusy: Bool
        var isOnScreen = true
        var now: TimeInterval
    }

    /// What the driver should hear when something new came up.
    struct Announcement: Equatable {
        /// A sound that calls for attention, before the text.
        var signal = false
        var text: String?
    }

    /// Call every second.
    func update(_ moment: Moment, settings: AppSettings) -> Announcement? {
        guard isAvailable, let path else { return nil }
        let expected = moment.traveled ?? position
        position = path.position(of: moment.vehicle.coordinate, near: expected) ?? expected
        pace = moment.pace
        if moment.isOnScreen { notifier.clear() }
        updateBorder(moment, path, settings)
        let old = weather
        weather = info.nearbyWeather(on: overview, position: position, coordinate: moment.vehicle.coordinate, at: .now, config: config)
        if let weather, weather.weather.id != old?.weather.id || weather.side != old?.side || weather.kilometers(config) != old?.kilometers(config) {
            TripLog.write("roadTemperature", ["station": weather.weather.name, "c": weather.weather.roadTemperature.map { TripLog.rounded($0, 1) },
                                              "m": TripLog.rounded(weather.distance), "side": weather.side.rawValue])
        }

        var spoken: [String] = []
        let camera = settings.speedCameraWarnings ? overview.speedCamera(ahead: position, speed: moment.vehicle.speed, config: config) : nil
        // The limit often drops just before the camera. Without a route only the limit here is known.
        let limit = camera.flatMap { path.speedLimit(at: $0.start) } ?? moment.vehicle.speedLimit
        let event = speedWatch.update(camera, position: position, speed: moment.vehicle.speed, limit: limit, now: moment.now)
        speedCamera = speedWatch.warning
        if let event, let camera {
            TripLog.write("speedCamera", ["id": camera.item.id, "event": "\(event)", "m": TripLog.rounded(camera.start - position), "kmh": TripLog.rounded(moment.vehicle.speed * 3.6),
                                          "limit": limit, "limitHere": moment.vehicle.speedLimit])
        }
        switch event {
        case .near: spoken.append(String(localized: "Fartkamera längre fram."))
        case .tooFast: if let limit { spoken.append(String(localized: "Fartkamera. Sänk farten till \(limit).")) }
        case .stillTooFast, nil: break
        }
        let signal = settings.speedSignal && (event == .tooFast || event == .stillTooFast)

        var ready = overview
        prefetchPictures(moment, settings)
        // A picture is of no use to someone who cannot see it. While one is shown, a newer one may still be on its way.
        ready.cameras.removeAll { !moment.isOnScreen || (!RoadPictures.isLoaded($0.item) && RoadNotice.camera($0).key != notice?.key) }
        let shown = scheduler.update(.init(now: moment.now, position: position, pace: moment.pace, timeToTurn: moment.timeToTurn, warnings: settings.roadWarnings,
                                           picturesWhenNeeded: settings.cameraPictures == .whenNeeded, isBusy: moment.isBusy,
                                           isNoticed: moment.isOnScreen || settings.notifications || (settings.voice && settings.spokenWarnings)), overview: ready)
        if shown != notice {
            let isNew = shown?.key != notice?.key
            if isNew {
                if let notice { TripLog.write("noticeGone", ["key": notice.key, "m": TripLog.rounded(notice.start - position)]) }
                TripLog.write("notice", ["key": shown?.key, "m": shown.map { TripLog.rounded($0.start - position) }, "pace": TripLog.rounded(moment.pace, 1),
                                         "turnS": moment.timeToTurn.map { TripLog.rounded($0) }])
            }
            notice = shown
            if isNew, let shown, let text = RoadTexts.spoken(shown, from: position, pace: moment.pace) { spoken.append(text) }
            if isNew, let shown, !moment.isOnScreen, settings.notifications, let message = RoadTexts.notification(shown, from: position, pace: moment.pace) {
                TripLog.write("notified", ["key": shown.key])
                notifier.send(shown.key, message.title, message.text)
            }
        }
        return spoken.isEmpty && !signal ? nil : Announcement(signal: signal, text: spoken.isEmpty ? nil : spoken.joined(separator: " "))
    }

    private func updateBorder(_ moment: Moment, _ path: RoutePath, _ settings: AppSettings) {
        if border != nil, moment.now - borderSince >= config.borderDuration || !settings.showsBorders { border = nil }
        guard let roadside, settings.showsBorders else {
            borderToShow = nil
            return
        }
        if moment.isOnScreen, let waiting = borderToShow {
            borderToShow = nil
            if moment.now - waiting.since <= config.borderPatience { show(waiting.crossing, at: moment.now) }
        }
        let here = roadside.municipality(at: moment.vehicle.coordinate)
        guard here != borderWatch.current else { return }
        let ahead = stride(from: config.borderStep, through: config.borderAhead, by: config.borderStep)
            .map { roadside.municipality(at: path.coordinate(at: min(path.length, position + $0))) }
        guard let crossing = borderWatch.update(here: here, ahead: ahead) else { return }
        borderToShow = nil
        if moment.isOnScreen { show(crossing, at: moment.now) } else {
            TripLog.write("borderHidden", ["to": crossing.municipality.id])
            borderToShow = (crossing, moment.now)
        }
    }

    private func show(_ crossing: BorderWatch.Crossing, at now: TimeInterval) {
        TripLog.write("border", ["to": crossing.municipality.id, "county": crossing.entersCounty])
        border = crossing
        borderSince = now
    }

    /// Fetches pictures ahead of time, so a card never opens with an empty frame.
    private func prefetchPictures(_ moment: Moment, _ settings: AppSettings) {
        let near = overview.cameras.filter {
            let distance = $0.start - position
            return distance >= config.cameraMinimumDistance && distance <= max(config.cameraDistance, max(moment.pace, 5) * config.cameraPrefetch)
                && (settings.cameraPictures == .always || overview.needsPicture($0, config: config))
        }.prefix(3)
        RoadPictures.prefetch(near.map(\.item))
    }
}

private extension RoadInfo {
    func isStale(_ fetched: Date?, _ feed: RoadFeed, _ now: Date) -> Bool { fetched.map { now.timeIntervalSince($0) >= feed.maximumAge } ?? true }
}
