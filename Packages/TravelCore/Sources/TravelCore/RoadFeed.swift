import Foundation

/// The open data the app downloads about the roads: how to ask for it and how to read the answers.
///
/// Everything is fetched for the whole country and matched to the trip on the phone, so the route is never sent anywhere.
public enum RoadFeed: String, CaseIterable, Sendable {
    case weather, incidents, conditions, stretchLines, cameras, speedCameras, warnings, restAreas, ferries, departures

    /// How long an answer is good for.
    public var refreshInterval: TimeInterval {
        switch self {
        case .incidents, .cameras: 5 * 60
        case .weather: 10 * 60
        case .conditions, .departures: 15 * 60
        case .warnings: 30 * 60
        case .restAreas: 24 * 3600
        case .stretchLines, .speedCameras, .ferries: 7 * 24 * 3600
        }
    }

    /// Older than this, the data says nothing about the road now and must not be shown.
    public var maximumAge: TimeInterval {
        switch self {
        case .incidents, .cameras: 30 * 60
        case .weather: 45 * 60
        case .conditions: 2 * 3600
        // Ferries follow a timetable, so an older answer still helps.
        case .warnings, .departures: 6 * 3600
        case .restAreas: 30 * 24 * 3600
        case .stretchLines, .speedCameras, .ferries: 90 * 24 * 3600
        }
    }

    /// Without these something may have happened on the road. The others are only for comfort.
    public var isAboutSafety: Bool {
        switch self {
        case .restAreas, .ferries, .departures: false
        default: true
        }
    }

    public func request(key: String) -> URLRequest {
        guard let query else {
            return URLRequest(url: URL(string: "https://opendata-download-warnings.smhi.se/ibww/api/version/1/warning.json")!)
        }
        var request = URLRequest(url: URL(string: "https://api.trafikinfo.trafikverket.se/v2/data.json")!)
        request.httpMethod = "POST"
        request.setValue("text/xml", forHTTPHeaderField: "Content-Type")
        let includes = query.fields.map { "<INCLUDE>\($0)</INCLUDE>" }.joined()
        request.httpBody = Data("""
            <REQUEST><LOGIN authenticationkey="\(key.filter { $0.isLetter || $0.isNumber })"/>\
            <QUERY objecttype="\(query.type)" schemaversion="\(query.version)" namespace="\(query.namespace)">\
            \(query.filter)\(includes)</QUERY></REQUEST>
            """.utf8)
        return request
    }

    private var query: (type: String, version: String, namespace: String, filter: String, fields: [String])? {
        switch self {
        case .weather:
            ("WeatherMeasurepoint", "2.1", "", "", ["Id", "Name", "Geometry.WGS84", "Observation.Sample", "Observation.Weather", "Observation.Surface",
                                                   "Observation.Air.Temperature", "Observation.Air.RelativeHumidity.Value", "Observation.Air.Dewpoint.Value",
                                                   "Observation.Air.VisibleDistance.Value", "Observation.Wind.Direction.Value",
                                                   "Observation.Aggregated10minutes.Wind.SpeedAverage.Value", "Observation.Aggregated10minutes.Wind.SpeedMax.Value"])
        case .incidents:
            // "Suspended" is roadwork that is paused, often for years. It is not on the road now.
            ("Situation", "1.6", "road.trafficinfo",
             #"<FILTER><ELEMENTMATCH><NE name="Deviation.Suspended" value="true"/><OR><GT name="Deviation.EndTime" value="$now"/>"#
                 + #"<EXISTS name="Deviation.EndTime" value="false"/></OR></ELEMENTMATCH></FILTER>"#,
             ["Id"] + ["MessageCode", "MessageCodeValue", "MessageTypeValue", "Message", "SeverityCode", "AffectedDirectionValue", "StartTime", "EndTime",
                       "Suspended", "ManagedCause", "RoadNumber", "LocationDescriptor", "Geometry.Point.WGS84", "Geometry.Line.WGS84"].map { "Deviation.\($0)" })
        case .conditions:
            ("RoadCondition", "1.2", "", "", ["Id", "ConditionCode", "ConditionText", "ConditionInfo", "Warning", "LocationText"])
        case .stretchLines:
            ("RoadCondition", "1.2", "", "", ["Id", "Geometry.WGS84"])
        case .cameras:
            ("Camera", "1.1", "road.infrastructure", #"<FILTER><EQ name="Active" value="true"/></FILTER>"#,
             ["Id", "Name", "Geometry.WGS84", "Direction", "CameraGroup", "PhotoTime", "PhotoUrl", "PhotoUrlThumbnail", "PhotoUrlFullsize"])
        case .speedCameras:
            ("TrafficSafetyCamera", "1", "", "", ["Id", "Geometry.WGS84", "Bearing"])
        case .restAreas:
            ("Parking", "1.4", "", #"<FILTER><AND><EQ name="Deleted" value="false"/><EQ name="UsageSenario" value="restArea"/></AND></FILTER>"#,
             ["Id", "Name", "Description", "OpenStatus", "OperationStatus", "Geometry.WGS84", "Equipment.Type"])
        case .ferries:
            ("FerryRoute", "1.2", "", #"<FILTER><EQ name="Deleted" value="false"/></FILTER>"#, ["Id", "Name", "Geometry.WGS84"])
        case .departures:
            // For all ferries, so that the question does not tell where the car is going.
            ("FerryAnnouncement", "1.2", "", #"<FILTER><AND><EQ name="Deleted" value="false"/><GT name="DepartureTime" value="$now"/>"#
                + #"<LT name="DepartureTime" value="$dateadd(0.08:00:00)"/></AND></FILTER>"#,
             ["Id", "DepartureTime", "FromHarbor.Name", "ToHarbor.Name", "Route.Id", "Info"])
        case .warnings: nil
        }
    }

    public struct Unreadable: Error {}

    // MARK: Reading

    public static func readWeather(_ data: Data) throws -> [RoadWeather] {
        struct Item: Decodable {
            struct Reading: Decodable { var Value: Double? }
            struct Surface: Decodable { var Temperature: Reading?; var Ice: Bool?; var Snow: Bool? }
            struct Air: Decodable { var Temperature: Reading?; var RelativeHumidity: Reading?; var Dewpoint: Reading?; var VisibleDistance: Reading? }
            struct Wind: Decodable { var Direction: Reading? }
            struct WindSpeed: Decodable { var SpeedAverage: Reading?; var SpeedMax: Reading? }
            struct Recent: Decodable { var Wind: WindSpeed? }
            struct Weather: Decodable { var Precipitation: String? }
            struct Observation: Decodable { var Sample: String; var Surface: Surface?; var Air: Air?; var Weather: Weather?; var Wind: [Wind]?; var Aggregated10minutes: Recent? }
            var Id: String; var Name: String?; var Geometry: Shape; var Observation: Observation
        }
        return try items(Item.self, "WeatherMeasurepoint", in: data).compactMap { item in
            guard let point = item.Geometry.coordinates.first, let time = date(item.Observation.Sample) else { return nil }
            let o = item.Observation
            return RoadWeather(id: item.Id, name: item.Name ?? "", coordinate: point, measuredAt: time,
                               roadTemperature: o.Surface?.Temperature?.Value, airTemperature: o.Air?.Temperature?.Value,
                               hasIce: o.Surface?.Ice ?? false, hasSnow: o.Surface?.Snow ?? false,
                               precipitation: o.Weather?.Precipitation.flatMap(RoadWeather.Precipitation.init),
                               wind: o.Aggregated10minutes?.Wind?.SpeedAverage?.Value, gust: o.Aggregated10minutes?.Wind?.SpeedMax?.Value,
                               windDirection: o.Wind?.first?.Direction?.Value, visibility: o.Air?.VisibleDistance?.Value,
                               humidity: o.Air?.RelativeHumidity?.Value, dewpoint: o.Air?.Dewpoint?.Value)
        }
    }

    public static func readIncidents(_ data: Data) throws -> [RoadIncident] {
        struct Lines: Decodable { var Point: Shape?; var Line: Shape? }
        struct Deviation: Decodable {
            var MessageCode: String?; var MessageCodeValue: String?; var MessageTypeValue: String?; var Message: String?
            var SeverityCode: Int?; var AffectedDirectionValue: String?; var StartTime: String?; var EndTime: String?
            var Suspended: Bool?; var ManagedCause: Bool?; var RoadNumber: String?; var LocationDescriptor: String?; var Geometry: Lines?
        }
        struct Item: Decodable { var Id: String; var Deviation: [Deviation]? }
        return try items(Item.self, "Situation", in: data).compactMap { item in
            // One event is described by several records: the cause, the closed lane, the lower speed limit and so on.
            let parts = (item.Deviation ?? []).filter { $0.Suspended != true }
            let kinds = parts.map { kind(code: $0.MessageCodeValue ?? "", type: $0.MessageTypeValue ?? "") }
            guard let index = parts.indices.first(where: { parts[$0].ManagedCause == true && kinds[$0] != nil }) ?? kinds.firstIndex(where: { $0 != nil }),
                  var kind = kinds[index] else { return nil }
            let main = parts[index]
            let line = main.Geometry?.Line?.coordinates ?? [], point = main.Geometry?.Point?.coordinates ?? []
            guard let start = main.StartTime.flatMap(date), !(line.isEmpty && point.isEmpty) else { return nil }
            if kinds.contains(.closed), kind != .accident { kind = .closed }
            let title = kind == .closed ? parts[kinds.firstIndex(of: .closed) ?? index].MessageCode : main.MessageCode
            return RoadIncident(id: item.Id, kind: kind, severity: parts.compactMap(\.SeverityCode).max() ?? 0, title: title ?? "",
                                message: main.Message.map(tidy).flatMap { $0.isEmpty ? nil : $0 }, road: main.RoadNumber, location: main.LocationDescriptor,
                                start: start, end: main.EndTime.flatMap(date), affectsOneDirection: main.AffectedDirectionValue == "OneDirection",
                                line: line.isEmpty ? point : simplified(line, tolerance: 8))
        }
    }

    private static func kind(code: String, type: String) -> RoadIncident.Kind? {
        switch code {
        case "roadClosed": return .closed
        case "speedRestrictionInOperation", "followDiversionSigns", "ferry", "noOvertaking": return nil
        case "severeFrostDamagedRoadway", "roadSurfaceInPoorCondition": return .damage
        default: break
        }
        switch type {
        case "Accident": return .accident
        case "AnimalPresenceObstruction": return .animals
        case "VehicleObstruction": return .vehicle
        case "MaintenanceWorks", "ConstructionWorks": return .roadwork
        case "GeneralObstruction", "EnvironmentalObstruction", "InfrastructureDamageObstruction", "AbnormalTraffic", "NonWeatherRelatedRoadConditions",
             "WeatherRelatedRoadConditions", "PoorEnvironmentConditions": return .obstacle
        case "RoadOrCarriagewayOrLaneManagement": return .restriction
        default: return nil
        }
    }

    /// Without lines, which are fetched separately because they are large and rarely change.
    public static func readConditions(_ data: Data) throws -> [RoadStretch] {
        struct Item: Decodable {
            var Id: String; var ConditionCode: Int; var ConditionText: String?; var ConditionInfo: [String]?; var Warning: [String]?; var LocationText: String?
        }
        return try items(Item.self, "RoadCondition", in: data).map {
            RoadStretch(id: $0.Id, code: $0.ConditionCode, title: $0.ConditionText ?? "", surface: $0.ConditionInfo ?? [], warnings: $0.Warning ?? [],
                        location: $0.LocationText)
        }
    }

    public static func readStretchLines(_ data: Data) throws -> [String: [Coordinate]] {
        struct Item: Decodable { var Id: String; var Geometry: Shape }
        return try Dictionary(items(Item.self, "RoadCondition", in: data).map { ($0.Id, simplified($0.Geometry.coordinates, tolerance: 8)) }) { a, _ in a }
    }

    public static func readCameras(_ data: Data) throws -> [RoadCamera] {
        struct Item: Decodable {
            var Id: String; var Name: String?; var Geometry: Shape; var Direction: Double?; var CameraGroup: String?
            var PhotoTime: String; var PhotoUrl: URL; var PhotoUrlThumbnail: URL?; var PhotoUrlFullsize: URL?
        }
        return try items(Item.self, "Camera", in: data).compactMap { item in
            guard let point = item.Geometry.coordinates.first, let time = date(item.PhotoTime) else { return nil }
            return RoadCamera(id: item.Id, name: item.Name ?? "", coordinate: point, direction: item.Direction, group: item.CameraGroup,
                              takenAt: time, picture: item.PhotoUrl, thumbnail: item.PhotoUrlThumbnail, fullSize: item.PhotoUrlFullsize)
        }
    }

    public static func readSpeedCameras(_ data: Data) throws -> [SpeedCamera] {
        struct Item: Decodable { var Id: String; var Geometry: Shape; var Bearing: Double }
        return try items(Item.self, "TrafficSafetyCamera", in: data).compactMap { item in
            item.Geometry.coordinates.first.map { SpeedCamera(id: item.Id, coordinate: $0, bearing: item.Bearing) }
        }
    }

    public static func readRestAreas(_ data: Data) throws -> [RestArea] {
        struct Equipment: Decodable { var `Type`: String }
        struct Item: Decodable {
            var Id: String; var Name: String?; var Description: String?; var OpenStatus: String?; var OperationStatus: String?
            var Geometry: Shape; var Equipment: [Equipment]?
        }
        return try items(Item.self, "Parking", in: data).compactMap { item in
            guard let point = item.Geometry.coordinates.first, let name = item.Name else { return nil }
            return RestArea(id: item.Id, name: name, coordinate: point, isOpen: item.OpenStatus != "closed", isLimited: item.OperationStatus == "limitedOperation",
                            facilities: Set((item.Equipment ?? []).compactMap { RestArea.Facility(rawValue: $0.Type) }),
                            description: item.Description.map(tidy).flatMap { $0.isEmpty ? nil : $0 })
        }
    }

    public static func readFerries(_ data: Data) throws -> [Ferry] {
        struct Item: Decodable { var Id: Int; var Name: String; var Geometry: Shape }
        return try items(Item.self, "FerryRoute", in: data).compactMap { item in
            item.Geometry.coordinates.first.map { Ferry(id: item.Id, name: item.Name, coordinate: $0) }
        }
    }

    public static func readDepartures(_ data: Data) throws -> [FerryDeparture] {
        struct Harbor: Decodable { var Name: String }
        struct Route: Decodable { var Id: Int }
        struct Item: Decodable { var Id: Int; var DepartureTime: String; var FromHarbor: Harbor; var ToHarbor: Harbor?; var Route: Route; var Info: [String]? }
        return try items(Item.self, "FerryAnnouncement", in: data).compactMap { item in
            guard let time = date(item.DepartureTime) else { return nil }
            return FerryDeparture(id: item.Id, ferry: item.Route.Id, leaves: time, from: item.FromHarbor.Name, to: item.ToHarbor?.Name ?? "",
                                  isOnRequest: (item.Info ?? []).contains { $0.localizedCaseInsensitiveContains("kallelse") })
        }.sorted { $0.leaves < $1.leaves }
    }

    public static func readWarnings(_ data: Data) throws -> [WeatherWarning] {
        struct Name: Decodable { var sv: String?; var code: String? }
        struct Event: Decodable { var sv: String?; var mhoClassification: Name? }
        struct Text: Decodable { var title: Name?; var text: Name? }
        struct Polygon: Decodable {
            var rings: [[Coordinate]]
            enum Keys: String, CodingKey { case geometry, type, coordinates }
            init(from decoder: any Decoder) throws {
                let geometry = try decoder.container(keyedBy: Keys.self).nestedContainer(keyedBy: Keys.self, forKey: .geometry)
                let polygons = try geometry.decode(String.self, forKey: .type) == "MultiPolygon"
                    ? geometry.decode([[[[Double]]]].self, forKey: .coordinates) : [geometry.decode([[[Double]]].self, forKey: .coordinates)]
                rings = polygons.compactMap(\.first).map { $0.filter { $0.count >= 2 }.map { Coordinate(latitude: $0[1], longitude: $0[0]) } }
            }
        }
        struct Area: Decodable {
            var id: Int; var approximateStart: String?; var approximateEnd: String?; var areaName: Name?; var warningLevel: Name?
            var eventDescription: Name?; var descriptions: [Text]?; var area: Polygon?
        }
        struct Warning: Decodable { var event: Event?; var warningAreas: [Lossy<Area>]? }
        return try JSONDecoder().decode([Lossy<Warning>].self, from: data).compactMap(\.value).flatMap { warning -> [WeatherWarning] in
            guard warning.event?.mhoClassification?.code != "OCE" else { return [] }  // for boats
            return (warning.warningAreas ?? []).compactMap(\.value).compactMap { area in
                let levels: [String: WeatherWarning.Level] = ["YELLOW": .yellow, "ORANGE": .orange, "RED": .red]
                guard let level = levels[area.warningLevel?.code ?? ""], let polygon = area.area, let start = area.approximateStart.flatMap(date) else { return nil }
                return WeatherWarning(id: area.id, level: level, title: area.eventDescription?.sv ?? warning.event?.sv ?? "", area: area.areaName?.sv ?? "",
                                      message: area.descriptions?.first { $0.title?.code == "INCIDENT" }?.text?.sv, start: start,
                                      end: area.approximateEnd.flatMap(date), rings: polygon.rings)
            }
        }
    }

    // MARK: Pieces

    /// Skips single records that do not look as expected instead of losing everything.
    private struct Lossy<Value: Decodable>: Decodable {
        var value: Value?
        init(from decoder: any Decoder) { value = try? Value(from: decoder) }
    }

    /// "POINT (13.02 63.56)", or a line or several lines, as longitude and latitude, sometimes with a height.
    private struct Shape: Decodable {
        var coordinates: [Coordinate]
        enum Keys: String, CodingKey { case WGS84 }
        init(from decoder: any Decoder) throws {
            let text = try decoder.container(keyedBy: Keys.self).decode(String.self, forKey: .WGS84)
            coordinates = text.split { "(),".contains($0) }.dropFirst().compactMap { part in
                let numbers = part.split(separator: " ").compactMap { Double($0) }
                return numbers.count >= 2 ? Coordinate(latitude: numbers[1], longitude: numbers[0]) : nil
            }
        }
    }

    private struct Answer<Item: Decodable>: Decodable {
        struct Response: Decodable { var RESULT: [[String: Lossy<[Lossy<Item>]>]] }
        var RESPONSE: Response
    }

    private static func items<Item: Decodable>(_ type: Item.Type, _ name: String, in data: Data) throws -> [Item] {
        guard let result = try JSONDecoder().decode(Answer<Item>.self, from: data).RESPONSE.RESULT.first, let list = result[name]?.value else { throw Unreadable() }
        return list.compactMap(\.value)
    }

    static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(text, strategy: .iso8601))
    }

    private static func tidy(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    /// Drops points that lie within `tolerance` meters of the simplified line (Douglas-Peucker).
    static func simplified(_ line: [Coordinate], tolerance: Double) -> [Coordinate] {
        guard line.count > 2 else { return line }
        let kLat = Coordinate.metersPerDegree, kLon = kLat * cos(line[0].latitude * .pi / 180)
        var keep = [Bool](repeating: false, count: line.count)
        keep[0] = true; keep[line.count - 1] = true
        var stack = [(0, line.count - 1)]
        while let (first, last) = stack.popLast() {
            guard last - first > 1 else { continue }
            let a = line[first], b = line[last]
            let dx = (b.longitude - a.longitude) * kLon, dy = (b.latitude - a.latitude) * kLat, squared = dx * dx + dy * dy
            var worst = 0.0, index = first
            for i in (first + 1)..<last {
                let x = (line[i].longitude - a.longitude) * kLon, y = (line[i].latitude - a.latitude) * kLat
                let t = squared > 0 ? min(1, max(0, (x * dx + y * dy) / squared)) : 0
                let d = hypot(x - t * dx, y - t * dy)
                if d > worst { worst = d; index = i }
            }
            if worst > tolerance { keep[index] = true; stack.append((first, index)); stack.append((index, last)) }
        }
        return line.indices.filter { keep[$0] }.map { line[$0] }
    }
}
