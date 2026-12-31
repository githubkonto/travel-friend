import Foundation
import Testing
@testable import TravelCore

struct RoadsideTests {
    /// The file that comes with the app.
    private static let bundled = Result {
        try Roadside(Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../App/Resources/roadside.json")))
    }

    @Test func knowsTheMunicipalitiesOfSweden() throws {
        let roadside = try Self.bundled.get()
        func name(_ latitude: Double, _ longitude: Double) -> String? { roadside.municipality(at: Coordinate(latitude: latitude, longitude: longitude))?.name }
        #expect(name(59.3793, 13.5036) == "Karlstads kommun")
        #expect(name(59.3293, 18.0686) == "Stockholms kommun")
        #expect(name(57.7089, 11.9746) == "Göteborgs Stad")
        #expect(name(67.8558, 20.2253) == "Kiruna kommun")
        #expect(name(59.91, 10.75) == nil, "Oslo")
        #expect(roadside.municipality(at: Coordinate(latitude: 58.446, longitude: 14.888))?.county == "Östergötlands län")
    }

    @Test func neighboursLeaveNoGapsAndLookupIsFast() throws {
        let roadside = try Self.bundled.get()
        // Straight across the country, from Uddevalla to Norrköping.
        let points = (0..<2_000).map { Coordinate(latitude: 58.35 + Double($0) * 0.00012, longitude: 11.95 + Double($0) * 0.0021) }
        let started = ContinuousClock.now
        #expect(points.allSatisfy { roadside.municipality(at: $0) != nil })
        #expect(ContinuousClock.now - started < .seconds(2), "2 000 lookups, also without optimisation")
    }

    @Test func chargersAreFastAndNamed() throws {
        let chargers = try Self.bundled.get().chargers
        #expect(chargers.count > 500)
        #expect(chargers.allSatisfy { $0.kw >= 50 && !$0.name.isEmpty })
    }

    private func town(_ id: String, _ county: String) -> Municipality { Municipality(id: id, name: id, county: county) }

    @Test func crossingIsToldOnceAndNotAtTheStart() {
        var watch = BorderWatch()
        let a = town("A", "X"), b = town("B", "X"), c = town("C", "Y")
        #expect(watch.update(here: a, ahead: [a]) == nil)
        #expect(watch.update(here: a, ahead: [b]) == nil)
        #expect(watch.update(here: b, ahead: [b]) == .init(municipality: b, entersCounty: false))
        #expect(watch.update(here: b, ahead: [b]) == nil)
        #expect(watch.update(here: c, ahead: [c])?.entersCounty == true)
    }

    @Test func aRoadThatOnlyTouchesABorderIsSilent() {
        var watch = BorderWatch()
        let a = town("A", "X"), b = town("B", "X")
        #expect(watch.update(here: a, ahead: [a]) == nil)
        #expect(watch.update(here: b, ahead: [a]) == nil)
        #expect(watch.update(here: a, ahead: [a]) == nil)
        #expect(watch.update(here: nil, ahead: [nil]) == nil, "abroad")
        #expect(watch.update(here: a, ahead: [a]) == nil, "back home again")
    }

    @Test func aRoadThatWindsAlongABorderIsToldWhenItHasSettled() {
        var watch = BorderWatch()
        let a = town("A", "X"), b = town("B", "Y")
        #expect(watch.update(here: a, ahead: [a, b, b]) == nil)
        #expect(watch.update(here: b, ahead: [b, a, b]) == nil)
        #expect(watch.update(here: a, ahead: [b, b, b]) == nil)
        #expect(watch.update(here: b, ahead: [b, b, b]) == .init(municipality: b, entersCounty: true), "also when the trip began close to the border")
    }
}

struct TripTimesTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private func after(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    @Test func drivingAndStandingAreCountedApart() {
        var times = TripTimes()
        for second in 0...600 { times.update(now: after(Double(second)), speed: second < 400 ? 20 : 0) }
        #expect(times.moving == 400 && times.standing == 200)
        #expect(times.averageSpeed(over: 8_000) == 20)
        #expect(times.started == start)
    }

    @Test func aGapCountsAsWhatTheCarDidBefore() {
        var times = TripTimes()
        times.update(now: start, speed: 20)
        times.update(now: after(300), speed: 0)
        times.update(now: after(400), speed: 20)
        #expect(times.moving == 300 && times.standing == 100)
    }

    @Test func averageNeedsSomethingToGoOn() {
        var times = TripTimes()
        #expect(times.averageSpeed(over: 0) == nil)
        for second in 0...30 { times.update(now: after(Double(second)), speed: 20) }
        #expect(times.averageSpeed(over: 600) == nil)
    }

    @Test func delayIsComparedWithTheFirstArrivalAndForgivesChosenDetours() {
        var times = TripTimes()
        #expect(times.delay(arrival: start) == nil)
        times.expect(after(3_600))
        times.expect(after(5_000))
        #expect(times.delay(arrival: after(3_900)) == 300)
        times.addDetour(240)
        #expect(times.delay(arrival: after(3_900)) == 60)
    }

    @Test func onlyAStandstillOfTenMinutesIsAPause() {
        var times = TripTimes(), second = 0.0
        func drive(_ seconds: Int, speed: Double) { for _ in 0..<seconds { times.update(now: after(second), speed: speed); second += 1 } }
        drive(3_600, speed: 20)
        drive(120, speed: 0)
        drive(600, speed: 20)
        #expect(times.sincePause > 4_300)
        drive(610, speed: 0)
        drive(60, speed: 20)
        #expect(times.sincePause < 75)
        #expect(times.standing > 720)
    }

    private func area(_ id: String, _ start: Double, open: Bool = true) -> OnRoad<RestArea> {
        OnRoad(item: RestArea(id: id, name: id, coordinate: Coordinate(latitude: 58, longitude: 15), isOpen: open, facilities: [.toilet]), start: start, end: start, pass: 0)
    }

    @Test func aPauseIsSuggestedAfterALongDriveAtTheNextOpenRestArea() {
        var advisor = PauseAdvisor()
        let areas = [area("passed", 9_000), area("too close", 11_000), area("closed", 18_000, open: false), area("good", 20_000), area("later", 24_000)]
        func advice(_ minutes: Double, left: TimeInterval = 7_200) -> String? {
            advisor.suggestion(sincePause: minutes * 60, position: 10_000, pace: 25, timeLeft: left, areas: areas)?.item.id
        }
        #expect(advice(100) == nil)
        #expect(advice(111) == "good")
        #expect(advice(111, left: 600) == nil, "soon there")
        advisor.advised(sincePause: 111 * 60)
        #expect(advice(120) == nil)
        #expect(advice(157) == "good")
        advisor.advised(sincePause: 157 * 60)
        #expect(advice(111) == "good", "a new stretch after a pause")
        #expect(advisor.suggestion(sincePause: 9_999, position: 10_000, pace: 25, timeLeft: 7_200, areas: [area("far", 60_000)]) == nil)
    }
}

struct RestAreaAndFerryTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private func rest(_ id: String, _ latitude: Double, _ longitude: Double) -> RestArea {
        RestArea(id: id, name: id, coordinate: Coordinate(latitude: latitude, longitude: longitude), isOpen: true, facilities: [.toilet])
    }

    @Test func restAreasBesideTheRoadInDrivingOrder() {
        var info = RoadInfo()
        info.restAreas = [rest("b", 58.5, 15.001), rest("a", 58.2, 14.999), rest("far", 58.3, 15.01)]
        #expect(RoadMatcher(path: northRoute()).overview(of: info, at: now).restAreas.map(\.item.id) == ["a", "b"])
    }

    @Test func theLeftSideOfAMotorwayIsMarked() {
        var info = RoadInfo()
        info.restAreas = [rest("right", 58.5, 15.001), rest("left", 58.2, 14.999)]
        func found(limit: Int) -> [String] {
            let line = northRoute()
            let path = RoutePath(coordinates: line.coordinates, duration: 4_000, speedLimits: Array(repeating: limit, count: line.coordinates.count - 1))!
            return RoadMatcher(path: path).overview(of: info, at: now).restAreas.filter { !$0.item.isAcross }.map(\.item.id)
        }
        #expect(found(limit: 110) == ["right"])
        #expect(found(limit: 80) == ["left", "right"])
    }

    private func departure(_ id: Int, _ minutes: Double, from: String, ferry: Int = 7) -> FerryDeparture {
        FerryDeparture(id: id, ferry: ferry, leaves: now.addingTimeInterval(minutes * 60), from: from, to: from == "Syd" ? "Nord" : "Syd", isOnRequest: false)
    }

    /// The route is on a ferry from 58.50 to 58.52.
    private func overview(harbors: [Harbor]) -> RoadOverview {
        var path = northRoute(), info = RoadInfo()
        path.ferries = [55_600...57_800]
        info.ferries = [Ferry(id: 7, name: "Testleden", coordinate: Coordinate(latitude: 58.51, longitude: 15)),
                        Ferry(id: 8, name: "En annan", coordinate: Coordinate(latitude: 58.7, longitude: 15))]
        info.departures = [departure(1, 10, from: "Syd"), departure(2, 20, from: "Nord"), departure(3, 41, from: "Syd"), departure(4, 60, from: "Syd"), departure(5, 60, from: "Syd", ferry: 8)]
        info.harbors = harbors
        return RoadMatcher(path: path).overview(of: info, at: now)
    }

    private let harbors = [Harbor(name: "Syd", coordinate: Coordinate(latitude: 58.5, longitude: 15)), Harbor(name: "Nord", coordinate: Coordinate(latitude: 58.52, longitude: 15)),
                           Harbor(name: "Syd", coordinate: Coordinate(latitude: 57, longitude: 12))]

    @Test func ferryOnTheRouteWithDeparturesFromThisSide() throws {
        let passage = try #require(overview(harbors: harbors).ferries.first)
        #expect(passage.item.ferry?.name == "Testleden")
        #expect(passage.item.departures.map(\.id) == [1, 3, 4])
        #expect(passage.item.departures(after: now.addingTimeInterval(38 * 60)).map(\.id) == [3, 4])
        #expect(passage.item.departures(after: now.addingTimeInterval(40 * 60)).map(\.id) == [4], "too late to get in line")
        #expect(overview(harbors: [harbors[1]]).ferries.first?.item.departures.map(\.id) == [1, 3, 4], "one known harbor is enough")
        #expect(overview(harbors: []).ferries.first?.item.departures.map(\.id) == [1, 2, 3, 4], "unknown direction")
    }

    @Test func aRouteBesideAFerryHasNone() {
        var info = RoadInfo()
        info.ferries = [Ferry(id: 7, name: "Testleden", coordinate: Coordinate(latitude: 58.51, longitude: 15))]
        #expect(RoadMatcher(path: northRoute()).overview(of: info, at: now).ferries.isEmpty)
    }

    @Test func ferryIsAnnouncedOnceInTime() {
        let o = overview(harbors: harbors)
        var s = RoadNoticeScheduler()
        func at(_ time: Double, _ position: Double) -> RoadNotice? { s.update(.init(now: time, position: position, pace: 20, timeToTurn: nil), overview: o) }
        #expect(at(0, 30_000) == nil)
        #expect(at(1, 40_000) == .ferry(o.ferries[0]))
        #expect(at(17, 40_320) == nil)
        #expect(at(60, 41_000) == nil)
    }

    private func answer(_ type: String, _ item: String) -> Data { Data(#"{"RESPONSE":{"RESULT":[{"\#(type)":[\#(item)]}]}}"#.utf8) }

    @Test func readsTheAnswersFromTrafikverket() throws {
        let area = try RoadFeed.readRestAreas(answer("Parking", """
            {"Equipment":[{"Type":"playground"},{"Type":"toilet","Accessibility":"handicappedAccessible"},{"Type":"somethingNew"}],"Geometry":{"WGS84":"POINT (13.899888 63.30411)"},
            "Id":"A","Name":"Mattmar","OpenStatus":"open","OperationStatus":"limitedOperation","Description":"Belysning. Lekplats.\\n"}
            """)).first
        #expect(area?.facilities == [.playground, .toilet])
        #expect(area?.isOpen == true && area?.isLimited == true && area?.description == "Belysning. Lekplats.")
        #expect(try RoadFeed.readFerries(answer("FerryRoute", #"{"Id":7,"Name":"Gullmarsleden","Geometry":{"WGS84":"POINT (11.51972 58.30261)"}},{"Id":8,"Name":"Utan plats"}"#)).map(\.id) == [7])
        let departures = try RoadFeed.readDepartures(answer("FerryAnnouncement", """
            {"Id":2,"DepartureTime":"2026-12-31T16:45:00.000+01:00","FromHarbor":{"Name":"Holmön"},"ToHarbor":{"Name":"Norrfjärden"},"Route":{"Id":4},"Info":["Kallelse- turen kallas 08.00"]},
            {"Id":1,"DepartureTime":"2026-12-31T16:00:00.000+01:00","FromHarbor":{"Name":"Norrfjärden"},"Route":{"Id":4}}
            """))
        #expect(departures.map(\.id) == [1, 2])
        #expect(departures.map(\.isOnRequest) == [false, true])
    }
}
