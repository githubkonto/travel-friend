import Foundation
import Testing
@testable import TravelCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func north(_ from: Double, _ to: Double, longitude: Double = 15, step: Double = 0.002) -> [Coordinate] {
    stride(from: from, through: to + 1e-9, by: step).map { Coordinate(latitude: $0, longitude: longitude) }
}

private func incident(_ id: String = "i", _ line: [Coordinate], kind: RoadIncident.Kind = .accident, oneWay: Bool = false, severity: Int = 4,
                      start: Date = now - 60, end: Date? = nil) -> RoadIncident {
    RoadIncident(id: id, kind: kind, severity: severity, title: "Olycka", start: start, end: end, affectsOneDirection: oneWay, line: line)
}

private func station(_ id: String, _ latitude: Double, _ temperature: Double?, longitude: Double = 15, age: TimeInterval = 300) -> RoadWeather {
    RoadWeather(id: id, name: id, coordinate: Coordinate(latitude: latitude, longitude: longitude), measuredAt: now - age, roadTemperature: temperature)
}

private func camera(_ id: String, _ latitude: Double, direction: Double? = nil, age: TimeInterval = 300) -> RoadCamera {
    RoadCamera(id: id, name: id, coordinate: Coordinate(latitude: latitude, longitude: 15), direction: direction, takenAt: now - age, picture: URL(string: "https://example.com")!)
}

private func stretch(_ id: String, _ line: [Coordinate], code: Int = 1, warnings: [String] = []) -> RoadStretch {
    RoadStretch(id: id, code: code, title: "", surface: [], warnings: warnings, line: line)
}

/// The route in all tests goes straight north from 58° to 59°, about 111 km.
struct RoadMatcherTests {
    private func overview(_ change: (inout RoadInfo) -> Void, path: RoutePath = northRoute()) -> RoadOverview {
        var info = RoadInfo()
        change(&info)
        return RoadMatcher(path: path).overview(of: info, at: now)
    }

    @Test func pointsOnTheRouteComeInDrivingOrder() {
        let o = overview { $0.weather = [station("b", 58.6, -2), station("a", 58.2, 1), station("far", 58.3, -9, longitude: 15.01), station("old", 58.4, -20, age: 9_000)] }
        #expect(o.weather.map(\.item.id) == ["a", "b"])
        #expect(abs(o.weather[0].start - 22_239) < 50)
        #expect(o.coldest?.item.id == "b")
    }

    @Test func incidentsAlongTheRouteCountButCrossingRoadsDoNot() {
        let crossing = (0...20).map { Coordinate(latitude: 58.5, longitude: 14.99 + Double($0) * 0.001) }
        let o = overview {
            $0.incidents = [incident("along", north(58.2, 58.22)), incident("crossing", crossing), incident("point", [Coordinate(latitude: 58.7, longitude: 15)]),
                            incident("future", north(58.3, 58.32), start: now + 3_600), incident("over", north(58.3, 58.32), end: now - 1)]
        }
        #expect(o.incidents.map(\.item.id) == ["along", "point"])
        #expect(abs(o.incidents[0].end - o.incidents[0].start - 2_224) < 50)
    }

    @Test func incidentsForTheOtherDirectionAreLeftOut() {
        let line = north(58.2, 58.22)
        let o = overview { $0.incidents = [incident("mine", line, oneWay: true), incident("other", line.reversed(), oneWay: true), incident("both", line.reversed())] }
        #expect(Set(o.incidents.map(\.item.id)) == ["mine", "both"])
    }

    @Test func aRouteThatStartsInsideAnEventStillHasIt() {
        let o = overview { $0.incidents = [incident("start", north(57.95, 58.004)), incident("turnsOff", north(58.5, 58.502) + [Coordinate(latitude: 58.502, longitude: 15.2)])] }
        #expect(o.incidents.map(\.item.id) == ["start"])
    }

    @Test func speedCamerasOnlyForCarsTheyLookAt() {
        let o = overview {
            $0.speedCameras = [SpeedCamera(id: "mine", coordinate: Coordinate(latitude: 58.3, longitude: 15), bearing: 180),
                               SpeedCamera(id: "other", coordinate: Coordinate(latitude: 58.3, longitude: 15), bearing: 0)]
        }
        #expect(o.speedCameras.map(\.item.id) == ["mine"])
        let position = o.speedCameras[0].start
        #expect(o.speedCamera(ahead: position - 900, speed: 25) == nil)
        #expect(o.speedCamera(ahead: position - 600, speed: 25) != nil)
        #expect(o.speedCamera(ahead: position - 450, speed: 5) != nil)
        #expect(o.speedCamera(ahead: position + 1, speed: 25) == nil)
    }

    @Test func outAndBackPassesTwiceAndSpeedCamerasFollowTheDirection() throws {
        let path = try #require(RoutePath(coordinates: north(58, 58.2) + north(58, 58.2).reversed().dropFirst(), duration: 3_000))
        let o = overview({
            $0.weather = [station("a", 58.1, 1)]
            $0.speedCameras = [SpeedCamera(id: "back", coordinate: Coordinate(latitude: 58.1, longitude: 15), bearing: 0)]
        }, path: path)
        #expect(o.weather.map(\.pass) == [0, 1])
        #expect(o.speedCameras.count == 1 && abs(o.speedCameras[0].start - 33_358) < 100)
    }

    @Test func theLimitIsTheOneAtThatPlace() throws {
        let line = north(58, 58.02, step: 0.01)
        let path = try #require(RoutePath(coordinates: line, duration: 100, speedLimits: [80, nil]))
        #expect(path.speedLimit(at: 500) == 80 && path.speedLimit(at: 1_500) == nil && path.speedLimit(at: -5) == 80)
        #expect(try #require(RoutePath(coordinates: line, duration: 100, speedLimits: [80])).speedLimit(at: 500) == nil, "does not fit the line")
        #expect(try #require(RoutePath(coordinates: line, duration: 100)).speedLimit(at: 500) == nil)
    }

    @Test func onlyACameraWithItsOwnStationHasConditions() throws {
        let o = overview {
            $0.cameras = [camera("with", 58.2), camera("without", 58.4), camera("stale", 58.6)]
            $0.cameras[0].group = "SE_STA_VVIS7"; $0.cameras[2].group = "SE_STA_VVIS8"
            $0.weather = [station("7", 58.2, -2, longitude: 15.01), station("near", 58.4, 3), station("8", 58.6, 1, age: 9_000)]
        }
        #expect(o.cameras.count == 3 && o.conditions.count == 1)
        #expect(o.conditions[o.cameras[0].id]?.weather.roadTemperature == -2)
    }

    @Test func oneCameraPerSpotLookingAhead() {
        let o = overview { $0.cameras = [camera("back", 58.3, direction: 180), camera("ahead", 58.3, direction: 5), camera("unknown", 58.3), camera("old", 58.5, age: 3_600)] }
        #expect(o.cameras.map(\.item.id) == ["ahead"])
    }

    @Test func picturesAreNeededWhenTheRoadMayBeDifficult() {
        func needed(_ change: (inout RoadInfo) -> Void) -> Bool {
            let o = overview { $0.cameras = [camera("c", 58.5)]; change(&$0) }
            return o.needsPicture(o.cameras[0], config: .init())
        }
        #expect(!needed { $0.weather = [station("a", 58.49, 6)] })
        #expect(needed { $0.weather = [station("a", 58.49, 0.5)] })
        #expect(!needed { $0.weather = [station("near", 58.49, 6), station("cold", 58.6, -5)] })
        #expect(needed { $0.stretches = [stretch("s", north(58.4, 58.6), code: 3)] })
        #expect(needed { $0.incidents = [incident("i", north(58.51, 58.52))] })
        #expect(!needed { $0.incidents = [incident("i", north(58.51, 58.52), kind: .roadwork, severity: 2)] })
    }

    @Test func warningAreasCoverPartOfTheRoute() {
        let ring = [(58.4, 14.0), (58.4, 16.0), (58.6, 16.0), (58.6, 14.0)].map { Coordinate(latitude: $0.0, longitude: $0.1) }
        let o = overview { $0.warnings = [WeatherWarning(id: 1, level: .yellow, title: "Snöfall", area: "", start: now, rings: [ring])] }
        #expect(o.warnings.count == 1 && abs(o.warnings[0].start - 44_478) < 2_100 && abs(o.warnings[0].end - 66_717) < 2_100)
    }

    @Test func withoutARouteTheRoadItselfIsFollowed() throws {
        var info = RoadInfo()
        let east = (0...50).map { Coordinate(latitude: 58.2, longitude: 15 + Double($0) * 0.002) }
        info.stretches = [stretch("a", north(58, 58.1)), stretch("b", north(58.1, 58.2).reversed()), stretch("sideRoad", east)]
        let car = Coordinate(latitude: 58.05, longitude: 15)
        let ahead = try #require(info.roadAhead(of: car, course: 3, speed: 20))
        #expect(abs(ahead.length - 16_679) < 100)
        #expect(ahead.coordinates.last == Coordinate(latitude: 58.2, longitude: 15))
        let back = try #require(info.roadAhead(of: car, course: 183, speed: 20))
        #expect(abs(back.length - 5_560) < 50)
        // On an unknown road: a short look straight ahead.
        let small = try #require(info.roadAhead(of: Coordinate(latitude: 58.05, longitude: 15.1), course: 90, speed: 20))
        #expect(abs(small.length - 1_500) < 10 && small.coordinates.last!.longitude > 15.1)
    }
}

struct SpeedCameraWatchTests {
    private let camera = OnRoad(item: SpeedCamera(id: "a", coordinate: Coordinate(latitude: 58, longitude: 15), bearing: 0), start: 1_000, end: 1_000, pass: 0)
    private func kmh(_ value: Double) -> Double { value / 3.6 }

    @Test func withinTheLimitThereIsNoSignal() {
        var w = SpeedCameraWatch()
        #expect(w.update(camera, position: 500, speed: kmh(83.4), limit: 80, now: 0) == .near)
        #expect(w.warning == SpeedCameraWarning(distance: 500, limit: 80, isTooFast: false))
        for s in 1..<25 { #expect(w.update(camera, position: 500 + Double(s) * 20, speed: kmh(83), limit: 80, now: Double(s)) == nil) }
        #expect(w.update(nil, position: 1_010, speed: kmh(83), limit: nil, now: 26) == nil && w.warning == nil)
    }

    @Test func tooFastAllTheWayGivesTwoSignals() {
        var w = SpeedCameraWatch()
        var events: [Double: SpeedCameraWatch.Event] = [:]
        for s in 0..<20 {
            let position = 500 + Double(s) * 25
            if let event = w.update(camera, position: position, speed: 25, limit: 80, now: Double(s)) { events[1_000 - position] = event }
        }
        #expect(events == [500: .tooFast, 200: .stillTooFast])
    }

    @Test func slowingDownEndsItAndSpeedingUpAgainGivesOnlyTheLastSignal() {
        var w = SpeedCameraWatch()
        #expect(w.update(camera, position: 500, speed: kmh(90), limit: 80, now: 0) == .tooFast)
        #expect(w.update(camera, position: 600, speed: kmh(80), limit: 80, now: 4) == nil && w.warning?.isTooFast == false)
        #expect(w.update(camera, position: 700, speed: kmh(90), limit: 80, now: 8) == nil && w.warning?.isTooFast == true)
        #expect(w.update(camera, position: 850, speed: kmh(90), limit: 80, now: 14) == .stillTooFast)
        #expect(w.update(camera, position: 900, speed: kmh(90), limit: 80, now: 16) == nil)
    }

    @Test func aLateSignalIsNotRepeatedAtOnceNorGivenTooLate() {
        var w = SpeedCameraWatch()
        #expect(w.update(camera, position: 500, speed: kmh(80), limit: 80, now: 0) == .near)
        #expect(w.update(camera, position: 780, speed: kmh(90), limit: 80, now: 12) == .tooFast)
        #expect(w.update(camera, position: 805, speed: kmh(90), limit: 80, now: 13) == nil)
        #expect(w.update(camera, position: 905, speed: kmh(90), limit: 80, now: 17) == .stillTooFast)
        var late = SpeedCameraWatch()
        #expect(late.update(camera, position: 500, speed: kmh(80), limit: 80, now: 0) == .near)
        #expect(late.update(camera, position: 960, speed: kmh(90), limit: 80, now: 20) == nil && late.warning?.isTooFast == true)
    }

    @Test func anUnknownLimitGivesTheOrdinaryWarning() {
        var w = SpeedCameraWatch()
        #expect(w.update(camera, position: 500, speed: kmh(150), limit: nil, now: 0) == .near)
        #expect(w.warning?.isTooFast == false)
    }

    @Test func eachCameraAndEachLaterVisitStartsAnew() {
        var w = SpeedCameraWatch(), other = camera
        other.item.id = "b"
        #expect(w.update(camera, position: 500, speed: 25, limit: 80, now: 0) == .tooFast)
        #expect(w.update(other, position: 500, speed: 25, limit: 80, now: 30) == .tooFast)
        #expect(w.update(other, position: 500, speed: 25, limit: 80, now: 700) == .tooFast)
    }
}

struct NearbyWeatherTests {
    /// The car drives north along longitude 15 from 58°. One degree is about 111.2 km.
    private func shown(at position: Double, on route: [(String, Double, Double?)], other: [RoadWeather] = [], date: Date = now) -> NearbyWeather? {
        func latitude(_ meters: Double) -> Double { 58 + meters / Coordinate.metersPerDegree }
        var info = RoadInfo(), o = RoadOverview()
        o.weather = route.map { OnRoad(item: station($0.0, latitude($0.1), $0.2), start: $0.1, end: $0.1, pass: 0) }
        info.weather = o.weather.map(\.item) + other
        return info.nearbyWeather(on: o, position: position, coordinate: Coordinate(latitude: latitude(position), longitude: 15), at: date)
    }

    @Test func theNearestAlongTheRouteWithDirection() {
        let route: [(String, Double, Double?)] = [("a", 1_000, 3), ("none", 6_000, nil), ("b", 9_000, -1)]
        let behind = shown(at: 4_000, on: route)
        #expect(behind?.weather.id == "a" && behind?.side == .behind && behind?.distance == 3_000 && behind?.kilometers() == 3)
        let ahead = shown(at: 7_000, on: route)
        #expect(ahead?.weather.id == "b" && ahead?.side == .ahead && ahead?.kilometers() == 2)
        #expect(shown(at: 60_000, on: route) == nil)
        #expect(shown(at: 4_000, on: route, date: now + 3_600) == nil)
    }

    @Test func hereNearAndFar() {
        let route: [(String, Double, Double?)] = [("a", 20_000, 3)]
        #expect(shown(at: 19_100, on: route)?.kilometers() == nil && shown(at: 20_900, on: route)?.kilometers() == nil)
        #expect(shown(at: 18_900, on: route)?.kilometers() == 1)
        #expect(shown(at: 10_100, on: route)?.isFar() == false && shown(at: 9_900, on: route)?.isFar() == true)
    }

    @Test func aStationAtAnotherRoadHasToBeMuchNearer() {
        // About 5.9 km east of the start.
        let other = [station("other", 58, 0, longitude: 15.1)]
        #expect(shown(at: 0, on: [("route", 8_000, 2)], other: other)?.weather.id == "route")
        let nearer = shown(at: 0, on: [("route", 10_000, 2)], other: other)
        #expect(nearer?.weather.id == "other" && nearer?.side == .elsewhere && nearer?.kilometers() == 6)
        #expect(shown(at: 0, on: [], other: other)?.side == .elsewhere)
        #expect(shown(at: 0, on: [], other: [station("far", 58, 0, longitude: 15.3)]) == nil)
    }

    @Test func aWindingRouteIsNotMistakenForAnotherRoad() {
        // The same station is 10 km along the route but only 4 km away in a straight line.
        var info = RoadInfo(), o = RoadOverview()
        let place = station("a", 58 + 4_000 / Coordinate.metersPerDegree, 1)
        info.weather = [place]
        o.weather = [OnRoad(item: place, start: 10_000, end: 10_000, pass: 0)]
        let shown = info.nearbyWeather(on: o, position: 0, coordinate: Coordinate(latitude: 58, longitude: 15), at: now)
        #expect(shown?.side == .ahead && shown?.distance == 10_000)
    }
}

struct RoadConditionsTests {
    private func conditions(heading: Double = 0, _ change: (inout RoadWeather) -> Void) -> RoadConditions {
        var weather = station("s", 58, 5)
        change(&weather)
        return RoadConditions(weather: weather, heading: heading)
    }

    @Test func ordinaryWeatherNeedsNoRemark() {
        let c = conditions { $0.visibility = 20_000; $0.wind = 3; $0.gust = 6; $0.windDirection = 90 }
        #expect(c.remarks.isEmpty && !c.isHardWind && !c.isColdRoad)
        #expect(conditions { _ in }.remarks.isEmpty)
    }

    @Test func hardWindIsASideWindOnlyAcrossTheRoad() {
        let west: (inout RoadWeather) -> Void = { $0.gust = 18; $0.windDirection = 270 }
        #expect(conditions(heading: 0, west).remarks == [.sideWind])
        #expect(conditions(heading: 180, west).remarks == [.sideWind])
        let ahead = conditions(heading: 270, west)
        #expect(ahead.remarks.isEmpty && ahead.isHardWind)
        #expect(conditions(heading: 315, west).remarks.isEmpty, "only 13 m/s of it is across the road")
    }

    @Test func theMostImportantComesFirst() {
        let c = conditions { $0.roadTemperature = 1; $0.visibility = 400; $0.hasIce = true; $0.precipitation = .freezingRain }
        #expect(c.remarks == [.freezingRain, .poorVisibility(meters: 400), .ice] && c.isColdRoad)
        #expect(conditions { $0.visibility = 1_000; $0.precipitation = .snow }.remarks == [.precipitation(.snow)])
    }
}

struct RoadNoticeTests {
    typealias Situation = RoadNoticeScheduler.Situation
    private func at(_ now: TimeInterval, _ position: Double, turn: TimeInterval? = nil, warnings: Bool = true, pictures: Bool = true, whenNeeded: Bool = false,
                    busy: Bool = false, noticed: Bool = true) -> Situation {
        Situation(now: now, position: position, pace: 20, timeToTurn: turn, warnings: warnings, pictures: pictures, picturesWhenNeeded: whenNeeded, isBusy: busy, isNoticed: noticed)
    }
    private func on<T>(_ item: T, _ start: Double, _ end: Double? = nil) -> OnRoad<T> { OnRoad(item: item, start: start, end: end ?? start, pass: 0) }

    @Test func aSeriousIncidentIsShownOnceInTime() {
        var o = RoadOverview(); o.incidents = [on(incident("a", []), 20_000, 21_000)]
        var s = RoadNoticeScheduler()
        #expect(s.update(at(0, 0), overview: o) == nil)              // 16 min away
        #expect(s.update(at(10, 9_000, turn: 10), overview: o) == nil)  // a turn is close
        #expect(s.update(at(20, 9_200), overview: o) == .incident(o.incidents[0]))
        #expect(s.update(at(30, 9_400), overview: o) != nil)
        #expect(s.update(at(35, 9_500), overview: o) == nil)
        #expect(s.update(at(60, 10_000), overview: o) == nil)
    }

    @Test func anIncidentWaitsUntilSomeoneCanNoticeIt() {
        var o = RoadOverview(); o.incidents = [on(incident("a", []), 10_000, 11_000)]
        var s = RoadNoticeScheduler()
        for second in 0..<300 { #expect(s.update(at(Double(second), Double(second) * 20, noticed: false), overview: o) == nil) }
        #expect(s.update(at(300, 6_000, turn: 10), overview: o) == nil, "a turn comes first")
        #expect(s.update(at(310, 6_200), overview: o) == .incident(o.incidents[0]))
        // Hidden after a few seconds: shown again.
        #expect(s.update(at(313, 6_260, noticed: false), overview: o) == nil)
        #expect(s.update(at(340, 6_800), overview: o) == .incident(o.incidents[0]))
        #expect(s.update(at(356, 7_100), overview: o) == nil)
        #expect(s.update(at(400, 8_000), overview: o) == nil, "seen once is enough")
    }

    @Test func anIncidentPassedUnseenIsNotShownAfterwards() {
        var o = RoadOverview(); o.incidents = [on(incident("a", []), 5_000, 6_000)]
        var s = RoadNoticeScheduler()
        s.update(at(0, 0, noticed: false), overview: o)
        #expect(s.update(at(310, 6_200), overview: o) == nil)
    }

    @Test func aHiddenSlipperyRoadComesBack() {
        var o = RoadOverview(); o.stretches = [on(stretch("a", [], code: 3), 0, 20_000)]
        var s = RoadNoticeScheduler()
        #expect(s.update(at(0, 100), overview: o) != nil)
        s.update(at(2, 140, noticed: false), overview: o)
        #expect(s.update(at(60, 1_300), overview: o) == .slippery(o.stretches[0]))
    }

    @Test func aClosedRoadIsToldEarlierAndMinorWorkNever() {
        var o = RoadOverview()
        o.incidents = [on(incident("w", [], kind: .roadwork, severity: 4), 5_000), on(incident("c", [], kind: .closed), 30_000)]
        var s = RoadNoticeScheduler()
        #expect(s.update(at(0, 0), overview: o) == .incident(o.incidents[1]))
    }

    @Test func aNoticeLeavesWhenATurnComesClose() {
        var o = RoadOverview(); o.incidents = [on(incident("a", []), 5_000)]
        var s = RoadNoticeScheduler()
        #expect(s.update(at(0, 0, turn: 25), overview: o) != nil)
        #expect(s.update(at(6, 100, turn: 19), overview: o) == nil)
    }

    @Test func slipperyRoadsAreRepeatedOnlyWhenWorse() {
        var o = RoadOverview()
        o.stretches = [on(stretch("a", [], code: 2, warnings: ["Risk för halka"]), 0, 10_000), on(stretch("b", [], code: 2, warnings: ["Risk för halka"]), 10_000, 20_000),
                       on(stretch("c", [], code: 3), 20_000, 30_000)]
        var s = RoadNoticeScheduler()
        #expect(s.update(at(0, 100), overview: o) == .slippery(o.stretches[0]))
        #expect(s.update(at(400, 8_000), overview: o) == nil)
        #expect(s.update(at(800, 16_000), overview: o) == .slippery(o.stretches[2]))
        #expect(s.update(at(900, 18_000), overview: o) == nil)
    }

    private func cameras(_ starts: Double...) -> RoadOverview {
        var o = RoadOverview()
        o.cameras = starts.enumerated().map { on(camera("\($0)", 58), $1) }
        return o
    }

    @Test func aPictureIsShownFromOneKilometerUntilTheCameraIsPassed() {
        let o = cameras(5_000)
        var s = RoadNoticeScheduler()
        #expect(s.update(at(0, 3_990), overview: o) == nil)
        for second in 0...50 { #expect(s.update(at(1 + Double(second), 4_000 + Double(second) * 20), overview: o) == .camera(o.cameras[0])) }
        #expect(s.update(at(52, 5_020), overview: o) == nil)
        #expect(s.update(at(53, 5_040), overview: o) == nil)
    }

    @Test func camerasCloseTogetherFollowEachOther() {
        let o = cameras(5_000, 5_600)
        var s = RoadNoticeScheduler()
        #expect(s.update(at(0, 4_700), overview: o) == .camera(o.cameras[0]))
        #expect(s.update(at(15, 5_000), overview: o) == .camera(o.cameras[0]))
        #expect(s.update(at(16, 5_020), overview: o) == .camera(o.cameras[1]))
    }

    @Test func aPictureDoesNotOpenBeforeATurnButStaysThroughIt() {
        let o = cameras(5_000)
        var s = RoadNoticeScheduler()
        #expect(s.update(at(0, 4_050, turn: 27), overview: o) == nil, "it would only flash by")
        #expect(s.update(at(0, 4_050, turn: 40), overview: o) != nil)
        #expect(s.update(at(20, 4_450, turn: 20), overview: o) != nil)
        #expect(s.update(at(21, 4_470, turn: 19), overview: o) == .camera(o.cameras[0]))
        #expect(s.update(at(40, 4_800, turn: 1), overview: o) == .camera(o.cameras[0]))
        #expect(s.update(at(50, 5_000, turn: 200), overview: o) == .camera(o.cameras[0]))
        #expect(s.update(at(51, 5_020, turn: 199), overview: o) == nil, "passed")
        // With the camera almost beside the car there is no point.
        s.reset()
        #expect(s.update(at(0, 4_900), overview: o) == nil)
    }

    @Test func aPictureGivesWayToAWarningAndComesBack() {
        var o = cameras(5_000)
        var s = RoadNoticeScheduler()
        #expect(s.update(at(0, 4_000), overview: o) == .camera(o.cameras[0]))
        o.incidents = [on(incident("a", []), 9_000)]
        #expect(s.update(at(5, 4_100), overview: o) == .incident(o.incidents[0]))
        #expect(s.update(at(19, 4_380), overview: o) == .incident(o.incidents[0]))
        #expect(s.update(at(20, 4_400), overview: o) == .camera(o.cameras[0]))
    }

    @Test func aWarningWaitsForTheTurnWhileThePictureStays() {
        var o = cameras(5_000)
        var s = RoadNoticeScheduler()
        #expect(s.update(at(0, 4_000, turn: 40), overview: o) == .camera(o.cameras[0]))
        o.incidents = [on(incident("a", []), 9_000)]
        #expect(s.update(at(25, 4_500, turn: 15), overview: o) == .camera(o.cameras[0]))
        #expect(s.update(at(41, 4_800, turn: 300), overview: o) == .incident(o.incidents[0]))
        #expect(s.update(at(45, 4_880, turn: 10), overview: o) == nil, "a warning still gives way to a turn")
    }

    @Test func aPictureGivesWayToASuggestion() {
        let o = cameras(5_000)
        var s = RoadNoticeScheduler()
        #expect(s.update(at(0, 4_000, busy: true), overview: o) == nil)
        #expect(s.update(at(20, 4_400), overview: o) == .camera(o.cameras[0]))
    }

    @Test func aClosedPictureStaysClosed() {
        let o = cameras(5_000, 5_600)
        var s = RoadNoticeScheduler()
        s.update(at(0, 4_100), overview: o)
        s.dismiss()
        #expect(s.update(at(1, 4_120), overview: o) == nil)
        #expect(s.update(at(26, 4_620), overview: o) == .camera(o.cameras[1]), "the next camera is another one")
    }

    @Test func picturesFollowTheSetting() {
        var o = cameras(5_000)
        var s = RoadNoticeScheduler()
        #expect(s.update(at(0, 4_500, pictures: false), overview: o) == nil)
        #expect(s.update(at(0, 4_500, whenNeeded: true), overview: o) == nil)
        o.weather = [on(station("w", 58, -3), 4_000)]
        #expect(s.update(at(0, 4_500, whenNeeded: true), overview: o) == .camera(o.cameras[0]))
    }

    @Test func anOpenNoticeFollowsNewDistancesAndLeavesWhenItIsOver() {
        var o = RoadOverview(); o.incidents = [on(incident("a", []), 5_000)]
        var s = RoadNoticeScheduler()
        let first = s.update(at(0, 0), overview: o)
        o.incidents = [on(incident("a", []), 4_900)]
        let second = s.update(at(5, 0), overview: o)
        #expect(second?.start == 4_900 && first?.key == second?.key)
        #expect(s.update(at(6, 0), overview: RoadOverview()) == nil)
    }

    @Test func thePositionOnTheRouteIsFoundNearWhereTheCarShouldBe() throws {
        let path = try #require(RoutePath(coordinates: north(58, 58.2) + north(58, 58.2).reversed().dropFirst(), duration: 3_000))
        let point = Coordinate(latitude: 58.1, longitude: 15)
        #expect(abs(try #require(path.position(of: point, near: 11_000)) - 11_119) < 20)
        #expect(abs(try #require(path.position(of: point, near: 33_000)) - 33_358) < 20)
        #expect(path.position(of: point, near: 22_000) == nil)
        #expect(path.position(of: Coordinate(latitude: 58.1, longitude: 15.1), near: 11_000) == nil)
    }
}
