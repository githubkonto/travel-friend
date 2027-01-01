import Foundation
import TravelCore

// Compares the routes of Stadia Maps and Mapbox between public places in Sweden.
// Without MAPBOX_TOKEN only Stadia Maps is described.
// Usage: STADIA_KEY=… MAPBOX_TOKEN=… swift run -c release route-compare <folder for the answers> [-texts]
// Answers already in the folder are used again, so that nothing is asked twice. Never add places from real trips.
let trips: [(name: String, stops: [(Double, Double)])] = [
    ("Stockholm–Göteborg", [(59.3303, 18.0586), (57.7089, 11.9735)]),
    ("Malmö–Kalmar", [(55.6090, 13.0007), (56.6610, 16.3550)]),
    ("Sundsvall–Östersund", [(62.3908, 17.3069), (63.1767, 14.6361)]),
    ("Umeå–Luleå", [(63.8300, 20.2650), (65.5840, 22.1550)]),
    ("Arvidsjaur–Jokkmokk", [(65.5903, 19.1800), (66.6066, 19.8229)]),
    ("Mora–Sveg", [(61.0070, 14.5430), (62.0346, 14.3580)]),
    ("Visby–Fårö", [(57.6390, 18.2960), (57.9170, 19.1330)]),
    ("Vaxholm–Ljusterö", [(59.4023, 18.3512), (59.5230, 18.6130)]),
    ("Göteborg–Hönö", [(57.7089, 11.9735), (57.6960, 11.6500)]),
    ("Vimmerby–Eksjö", [(57.6650, 15.8550), (57.6660, 14.9720)]),
    ("Ystad–Simrishamn–Kristianstad", [(55.4295, 13.8200), (55.5565, 14.3500), (56.0294, 14.1567)]),
    ("Gamla Uppsala–Sigtuna", [(59.8980, 17.6330), (59.6170, 17.7230)]),
]

guard CommandLine.arguments.count >= 2 else {
    print("Usage: route-compare <folder for the answers> [-texts]")
    exit(2)
}
let folder = URL(filePath: CommandLine.arguments[1]), showsTexts = CommandLine.arguments.contains("-texts")
let environment = ProcessInfo.processInfo.environment

/// The answer from the folder, or from the service when it is not there yet.
func routes(_ file: String, _ request: @autoclosure () throws -> URLRequest) async throws -> [ValhallaRoute] {
    let url = folder.appending(path: file + ".json")
    if let saved = try? Data(contentsOf: url) { return try ValhallaRoute.routes(from: saved) }
    let (data, response) = try await URLSession.shared.data(for: request())
    let routes = try ValhallaRoute.routes(from: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    try data.write(to: url)
    try await Task.sleep(for: .seconds(1))
    return routes
}

/// Mapbox answers in nearly the same form as Valhalla. Without traffic, as the routes from Stadia Maps.
func mapboxRequest(_ stops: [Coordinate]) -> URLRequest {
    let list = stops.map { "\($0.longitude),\($0.latitude)" }.joined(separator: ";")
    var url = URLComponents(string: "https://api.mapbox.com/directions/v5/mapbox/driving/\(list)")!
    url.queryItems = ["annotations": "maxspeed", "geometries": "polyline6", "overview": "full", "steps": "true", "language": "sv",
                      "voice_instructions": "true", "voice_units": "metric", "access_token": environment["MAPBOX_TOKEN"] ?? ""]
        .map { URLQueryItem(name: $0.key, value: $0.value) }
    return URLRequest(url: url.url!, timeoutInterval: 30)
}

extension RoutePath {
    func isFerry(at distance: Double) -> Bool { ferries.contains { $0.contains(distance) } }
    /// Every hundred meters of road.
    var samples: [Double] { stride(from: 50, to: length, by: 100).filter { !isFerry(at: $0) } }
    var knownLimits: Double { Double(samples.count { speedLimit(at: $0) != nil }) / Double(max(1, samples.count)) }
}

func percent(_ value: Double) -> String { "\(Int((value * 100).rounded())) %" }

func ferries(_ route: ValhallaRoute) -> (count: Int, time: Double) {
    (route.path.ferries.count, route.legs.flatMap(\.steps).filter(\.isFerry).reduce(0) { $0 + $1.duration })
}

func describe(_ name: String, _ route: ValhallaRoute) {
    let path = route.path, ferry = ferries(route), road = Double(path.samples.count) * 100
    // The time at exactly the speed limit, where it is known, says if the travel time is reasonable.
    let known = path.samples.compactMap(path.speedLimit)
    let average = road / 1000 / ((route.duration - ferry.time) / 3600)
    let allowed = Double(known.count) / known.reduce(0) { $0 + 1 / Double($1) }
    print("""
          \(name): \(Int(route.distance / 1000)) km, \(Int(route.duration / 60)) min, limits known \(percent(path.knownLimits)), \
        on average \(Int(average)) km/h where \(Int(allowed)) is allowed, \(ferry.count) ferries (\(Int(ferry.time / 60)) min), \
        \(route.legs.flatMap(\.steps).count) steps
        """)
    // Where the limit is missing, by road.
    var position = 0.0, missing: [String: Double] = [:]
    for step in route.legs.flatMap(\.steps) {
        let end = position + step.distance
        let unknown = path.samples.filter { $0 >= position && $0 < end && path.speedLimit(at: $0) == nil }.count
        if unknown > 0 { missing[(step.codes + step.names).first ?? "?", default: 0] += Double(unknown) / 10 }
        position = end
    }
    let list = missing.sorted { $0.value > $1.value }.prefix(5).map { "\($0.key) \(String(format: "%.1f", $0.value)) km" }
    if !list.isEmpty { print("    limit missing on: \(list.joined(separator: ", "))") }
    if showsTexts {
        for text in Set(route.legs.flatMap(\.steps).flatMap(\.announcements).map(\.text)).sorted() { print("    \(text)") }
    }
}

func reason(_ error: any Error) -> String {
    // Errors from URLSession can hold the address and with it the key, so only the description is shown.
    (error as? ValhallaError).map { "\($0)" } ?? error.localizedDescription
}

for trip in trips {
    let stops = trip.stops.map { Coordinate(latitude: $0.0, longitude: $0.1) }, file = trip.name.replacingOccurrences(of: " ", with: "-")
    print(trip.name)
    do {
        let s = try await routes("stadia-" + file, try ValhallaRoute.request(from: stops[0], to: Array(stops.dropFirst()), key: environment["STADIA_KEY"] ?? ""))[0]
        describe("Stadia", s)
        guard environment["MAPBOX_TOKEN"] != nil else { continue }
        let m = try await routes("mapbox-" + file, mapboxRequest(stops))[0]
        describe("Mapbox", m)
        var shared = 0, both = 0, equal = 0
        for distance in s.path.samples {
            let hit = m.path.project(s.path.coordinate(at: distance))
            guard hit.offset < 40 else { continue }
            shared += 1
            guard let a = s.path.speedLimit(at: distance), let b = m.path.speedLimit(at: hit.distanceAlong) else { continue }
            both += 1
            if a == b { equal += 1 }
        }
        let time = (s.duration - ferries(s).time) / (m.duration - ferries(m).time)
        print("""
              Stadia against Mapbox: \(String(format: "%+.1f %%", (time - 1) * 100)) time on the road, the same road for \
            \(percent(Double(shared) / Double(max(1, s.path.samples.count)))), the same limit in \(percent(Double(equal) / Double(max(1, both)))) of \(both) points
            """)
    } catch { print("  \(reason(error))") }
}
