import Foundation
import Testing
@testable import TravelCore

/// Real answers, shortened.
struct RoadFeedTests {
    private func answer(_ type: String, _ items: String) -> Data { Data(#"{"RESPONSE":{"RESULT":[{"\#(type)":[\#(items)]}]}}"#.utf8) }

    @Test func requestsAskForTheWholeCountryAndCarryTheKey() throws {
        for feed in RoadFeed.allCases {
            let request = feed.request(key: "abc123\"/>")
            #expect(request.url?.scheme == "https")
            guard feed != .warnings else { #expect(request.httpBody == nil); continue }
            let body = try String(decoding: #require(request.httpBody), as: UTF8.self)
            #expect(body.contains(#"authenticationkey="abc123"/>"#))
            #expect(!body.contains("WITHIN") && !body.contains("NEAR"))
            #expect(XMLParser(data: Data(body.utf8)).parse())
        }
    }

    @Test func weatherSurvivesMissingAndOddValues() throws {
        let stations = try RoadFeed.readWeather(answer("WeatherMeasurepoint", """
            {"Id":"222","Name":"Stocksund","Geometry":{"WGS84":"POINT (18.04221 59.38437)"},"Observation":{"Sample":"2026-12-23T17:35:03.001+01:00",\
            "Weather":{"Precipitation":"freezing_rain"},"Surface":{"Temperature":{"Origin":"measured","Value":1.7}},\
            "Air":{"Temperature":{"Value":2.4},"RelativeHumidity":{"Value":93.4},"Dewpoint":{"Value":-1.2},"VisibleDistance":{"Value":400}},\
            "Wind":[{"Direction":{"Value":128}}],"Aggregated10minutes":{"Wind":{"SpeedAverage":{"Value":6.2},"SpeedMax":{"Value":11}}}}},
            {"Id":"9","Geometry":{"WGS84":"POINT (18 59 12.5)"},"Observation":{"Sample":"2026-12-23T17:35:03+01:00","Weather":{"Precipitation":"no"},"Surface":{"Temperature":{"Origin":"measured"},"Ice":true}}},
            {"Id":"broken"}
            """))
        #expect(stations.map(\.id) == ["222", "9"])
        #expect(stations[0].coordinate == Coordinate(latitude: 59.38437, longitude: 18.04221))
        #expect(stations[0].roadTemperature == 1.7 && stations[0].airTemperature == 2.4)
        #expect(stations[0].precipitation == .freezingRain && stations[0].isWintry(below: 1))
        #expect(stations[0].wind == 6.2 && stations[0].gust == 11 && stations[0].windDirection == 128)
        #expect(stations[0].visibility == 400 && stations[0].humidity == 93.4 && stations[0].dewpoint == -1.2)
        #expect(stations[1].wind == nil && stations[1].visibility == nil && stations[1].precipitation == nil)
        #expect(stations[1].roadTemperature == nil && stations[1].hasIce)
        #expect(abs(stations[0].measuredAt.timeIntervalSince1970 - 1798043703.001) < 0.01)
    }

    @Test func oneEventIsOneIncidentAndAClosedRoadWins() throws {
        func part(_ code: String, _ type: String, _ title: String, _ more: String = "") -> String {
            """
            {"AffectedDirectionValue":"BothDirections","EndTime":"2027-09-30T16:00:00.000+02:00","StartTime":"2021-11-01T07:00:00.000+01:00",\
            "Geometry":{"Point":{"WGS84":"POINT (17.92 62.90)"},"Line":{"WGS84":"LINESTRING (17.9257 62.9002, 17.9277 62.9019)"}},\
            "Message":"Gålåbron avstängd.  \\n\\n","MessageCode":"\(title)","MessageCodeValue":"\(code)","MessageTypeValue":"\(type)","RoadNumber":"Väg 332","SeverityCode":5\(more)}
            """
        }
        let work = part("roadworks", "MaintenanceWorks", "Vägarbete", #","ManagedCause":true"#)
        let closed = part("roadClosed", "RoadOrCarriagewayOrLaneManagement", "Vägen avstängd")
        let speed = part("speedRestrictionInOperation", "SpeedManagement", "Hastighetsbegränsning gäller")
        let paused = part("roadworks", "MaintenanceWorks", "Vägarbete", #","Suspended":true"#)
        let found = try RoadFeed.readIncidents(answer("Situation", """
            {"Id":"a","Deviation":[\(speed),\(work),\(closed)]},{"Id":"b","Deviation":[\(speed)]},{"Id":"c","Deviation":[\(paused)]},{"Id":"d","Deleted":true}
            """))
        #expect(found.map(\.id) == ["a"])
        #expect(found[0].kind == .closed && found[0].title == "Vägen avstängd" && found[0].severity == 5)
        #expect(found[0].message == "Gålåbron avstängd.")
        #expect(found[0].line.count == 2 && !found[0].affectsOneDirection)
    }

    @Test func camerasConditionsAndSpeedCameras() throws {
        let cameras = try RoadFeed.readCameras(answer("Camera", """
            {"Direction":235,"Id":"SE_1","Name":"Falutorget Norra","CameraGroup":"SE_STA_VVIS222","PhotoTime":"2026-12-23T17:40:48.000+01:00",\
            "PhotoUrl":"https://example.com/a.jpg","PhotoUrlThumbnail":"https://example.com/a_t.jpg","Geometry":{"WGS84":"POINT (11.98 57.71)"}}
            """))
        #expect(cameras.first?.stationID == "222" && cameras.first?.direction == 235 && cameras.first?.fullSize == nil)
        let stretches = try RoadFeed.readConditions(answer("RoadCondition", """
            {"Id":"4125","ConditionCode":2,"ConditionInfo":["fläckvis Våt"],"ConditionText":"Besvärligt (risk för)","LocationText":"E 4 Gnarp","Warning":["Risk för halka"]},
            {"Id":"1","ConditionCode":2},{"Id":"2","ConditionCode":3}
            """))
        #expect(stretches.map(\.isSlippery) == [true, false, true])
        let speed = try RoadFeed.readSpeedCameras(answer("TrafficSafetyCamera", #"{"Bearing":85,"Geometry":{"WGS84":"POINT (23.9 65.8)"},"Id":"25010020"}"#))
        #expect(speed.first?.bearing == 85)
    }

    @Test func onlyRoadWarningsWithALevelAreKept() throws {
        func warning(_ id: Int, group: String, level: String) -> String {
            """
            {"id":\(id),"event":{"sv":"Vind","mhoClassification":{"code":"\(group)"}},"warningAreas":[{"id":\(id),"approximateStart":"2026-04-20T22:00:00.000Z",\
            "areaName":{"sv":"Skåne län"},"warningLevel":{"code":"\(level)"},"eventDescription":{"sv":"Vind"},"descriptions":[{"title":{"code":"INCIDENT"},"text":{"sv":"Hårda byar."}}],\
            "area":{"type":"Feature","geometry":{"type":"Polygon","coordinates":[[[14,58],[16,58],[16,59],[14,59],[14,58]]]}}}]}
            """
        }
        let data = Data("[\(warning(1, group: "MET", level: "ORANGE")),\(warning(2, group: "HYD", level: "MESSAGE")),\(warning(3, group: "OCE", level: "RED"))]".utf8)
        let found = try RoadFeed.readWarnings(data)
        #expect(found.map(\.id) == [1])
        #expect(found[0].level == .orange && found[0].message == "Hårda byar.")
        #expect(found[0].contains(Coordinate(latitude: 58.5, longitude: 15)) && !found[0].contains(Coordinate(latitude: 57.9, longitude: 15)))
        #expect(try RoadFeed.readWarnings(Data("[]".utf8)).isEmpty)
    }

    @Test func anErrorAnswerIsNotReadAsAnEmptyRoad() {
        let error = Data(#"{"RESPONSE":{"RESULT":[{"ERROR":{"SOURCE":"Security","MESSAGE":"Invalid authentication"}}]}}"#.utf8)
        #expect(throws: (any Error).self) { try RoadFeed.readIncidents(error) }
        #expect(throws: (any Error).self) { try RoadFeed.readWeather(Data("<html>".utf8)) }
    }

    @Test func simplifyingKeepsTheShape() {
        let straight = (0...100).map { Coordinate(latitude: 58 + Double($0) * 0.001, longitude: 15) }
        #expect(RoadFeed.simplified(straight, tolerance: 8).count == 2)
        let corner = straight + (1...100).map { Coordinate(latitude: 58.1, longitude: 15 + Double($0) * 0.001) }
        #expect(RoadFeed.simplified(corner, tolerance: 8) == [corner[0], corner[100], corner[200]])
    }
}
