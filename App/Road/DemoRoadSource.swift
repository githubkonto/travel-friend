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
        case .weather: answer("WeatherMeasurepoint", [("1", "Ödeshög", "14.668 58.262", 0.4), ("2", "Vadstena", "14.888 58.446", -2.3)].map {
            #"{"Id":"\#($0.0)","Name":"\#($0.1)","Geometry":{"WGS84":"POINT (\#($0.2))"},"Observation":{"Sample":"\#(now)","Surface":{"Temperature":{"Value":\#($0.3)}}}}"#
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
                {"Id":"\($0.0)","Name":"\($0.1)","Geometry":{"WGS84":"POINT (\($0.2))"},"PhotoTime":"\(now)","PhotoUrl":"\(picture).jpg",\
                "PhotoUrlThumbnail":"\(picture)_thumbnail.jpg","PhotoUrlFullsize":"\(picture)_fullsize.jpg"}
                """
        })
        case .speedCameras: answer("TrafficSafetyCamera", [#"{"Id":"1","Bearing":200,"Geometry":{"WGS84":"POINT (14.672 58.290)"}}"#])
        case .warnings: Data("[]".utf8)
        }
    }

    private func answer(_ type: String, _ items: [String]) -> Data { Data(#"{"RESPONSE":{"RESULT":[{"\#(type)":[\#(items.joined(separator: ","))]}]}}"#.utf8) }
}
#endif
