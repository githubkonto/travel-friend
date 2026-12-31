#if DEBUG
import Foundation
import TravelCore

/// Made-up road information along the demo drive, in the same format as the real services. The pictures are real.
struct DemoRoadSource: RoadSource {
    func saved(_ feed: RoadFeed) async -> (data: Data, date: Date)? { nil }

    func fetch(_ feed: RoadFeed) async throws -> Data {
        if UserDefaults.standard.bool(forKey: "roadOffline") { throw URLError(.notConnectedToInternet) }
        let now = Date.now.addingTimeInterval(-300).formatted(.iso8601), later = Date.now.addingTimeInterval(7_200).formatted(.iso8601)
        return switch feed {
        // Alvastra has a hard side wind and snow, Motala nothing special, and the camera in Vadstena no station of its own.
        case .weather: answer("WeatherMeasurepoint", [("1", "Ödeshög", "14.668 58.262", 0.4, 0.9, 3.0, 5.0, 20_000, "no"), ("2", "Vadstena", "14.888 58.446", -2.3, -1.8, 4.0, 7.0, 20_000, "no"),
                                                      ("537", "Alvastra", "14.690 58.318", -1.6, -0.8, 11.0, 18.0, 400, "snow"), ("547", "Motala", "14.985 58.505", 2.2, 3.1, 2.0, 4.0, 20_000, "no")].map {
            #"{"Id":"\#($0.0)","Name":"\#($0.1)","Geometry":{"WGS84":"POINT (\#($0.2))"},"Observation":{"Sample":"\#(now)","Weather":{"Precipitation":"\#($0.8)"},"#
                + #""Surface":{"Temperature":{"Value":\#($0.3)}},"Air":{"Temperature":{"Value":\#($0.4)},"RelativeHumidity":{"Value":93},"Dewpoint":{"Value":-1.7},"#
                + #""VisibleDistance":{"Value":\#($0.7)}},"Wind":[{"Direction":{"Value":290}}],"Aggregated10minutes":{"Wind":{"SpeedAverage":{"Value":\#($0.5)},"SpeedMax":{"Value":\#($0.6)}}}}}"#
        })
        case .incidents: answer("Situation", [
            ("1", "Olycka", "accident", "Accident", 4, "Väg 50", "Två personbilar. Ett körfält är avstängt.", "14.752 58.372, 14.790 58.398"),
            ("2", "Vägarbete", "roadworks", "MaintenanceWorks", 2, "Väg 50", "Vägrenen är avstängd.", "14.935 58.470, 14.985 58.505"),
        ].map {
            """
            {"Id":"\($0.0)","Deviation":[{"MessageCode":"\($0.1)","MessageCodeValue":"\($0.2)","MessageTypeValue":"\($0.3)","SeverityCode":\($0.4),"RoadNumber":"\($0.5)",\
            "Message":"\($0.6)","StartTime":"\(now)","EndTime":"\(later)","Geometry":{"Line":{"WGS84":"LINESTRING (\($0.7))"}}}]}
            """
        })
        case .conditions: answer("RoadCondition", [
            #"{"Id":"1","ConditionCode":1,"ConditionText":"Normalt"}"#,
            #"{"Id":"2","ConditionCode":2,"ConditionText":"Besvärligt (risk för)","ConditionInfo":["fläckvis Tunn is"],"Warning":["Risk för halka"]}"#,
        ])
        case .stretchLines: answer("RoadCondition", [("1", "14.655 58.235, 14.668 58.262, 14.672 58.290, 14.690 58.318, 14.715 58.345, 14.752 58.372, 14.790 58.398"),
                                                     ("2", "14.790 58.398, 14.835 58.420, 14.888 58.446, 14.935 58.470, 14.985 58.505, 15.036 58.538")].map {
            #"{"Id":"\#($0.0)","Geometry":{"WGS84":"LINESTRING (\#($0.1))"}}"#
        })
        case .cameras: answer("Camera", [("1", "Alvastra", "14.690 58.318", "537"), ("2", "Vadstena", "14.888 58.446", "529"), ("3", "Motala", "14.985 58.505", "547")].map {
            let picture = "https://api.trafikinfo.trafikverket.se/v2/Images/data/road.infrastructure.camera/RoadConditionCamera_VViS_\($0.3)_K1"
            return """
                {"Id":"\($0.0)","Name":"\($0.1)","CameraGroup":"\($0.3 == "529" ? "" : "SE_STA_VVIS\($0.3)")","Geometry":{"WGS84":"POINT (\($0.2))"},"PhotoTime":"\(now)","PhotoUrl":"\(picture).jpg",\
                "PhotoUrlThumbnail":"\(picture)_thumbnail.jpg","PhotoUrlFullsize":"\(picture)_fullsize.jpg"}
                """
        })
        case .speedCameras: answer("TrafficSafetyCamera", [#"{"Id":"1","Bearing":200,"Geometry":{"WGS84":"POINT (14.672 58.290)"}}"#])
        case .warnings: Data("[]".utf8)
        case .restAreas: answer("Parking", [
            #"{"Id":"1","Name":"Ombergsliden","OpenStatus":"open","OperationStatus":"inOperation","Geometry":{"WGS84":"POINT (14.7155 58.3450)"},"Equipment":[{"Type":"toilet"},{"Type":"picnicFacilities"},{"Type":"playground"}]}"#,
            #"{"Id":"2","Name":"Tåkern","OpenStatus":"open","OperationStatus":"inOperation","Geometry":{"WGS84":"POINT (14.8355 58.4200)"},"Equipment":[{"Type":"toilet"},{"Type":"picnicFacilities"}]}"#])
        case .ferries: answer("FerryRoute", [#"{"Id":1,"Name":"Demoleden","Geometry":{"WGS84":"POINT (14.960 58.4875)"}}"#])
        case .departures: answer("FerryAnnouncement", (1...12).map { number in
            #"{"Id":\#(number),"DepartureTime":"\#(Date(timeIntervalSince1970: ((Date.now.timeIntervalSince1970 / 1_200).rounded(.down) + Double(number)) * 1_200).formatted(.iso8601))","#
                + #""FromHarbor":{"Name":"Borghamn"},"ToHarbor":{"Name":"Motala"},"Route":{"Id":1}}"#
        })
        }
    }

    private func answer(_ type: String, _ items: [String]) -> Data { Data(#"{"RESPONSE":{"RESULT":[{"\#(type)":[\#(items.joined(separator: ","))]}]}}"#.utf8) }
}
#endif
