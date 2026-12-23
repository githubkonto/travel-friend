import Foundation
import TravelCore

// Usage: swift run -c release places-preview <places.sqlite> <count> <width km> <lat,lon> <lat,lon> ...
let arguments = CommandLine.arguments
let stops = arguments.dropFirst(4).compactMap { text -> Coordinate? in
    let parts = text.split(separator: ",").compactMap { Double($0) }
    return parts.count == 2 ? Coordinate(latitude: parts[0], longitude: parts[1]) : nil
}
guard stops.count >= 2, let count = Int(arguments[2]), let width = Double(arguments[3]) else {
    print("Usage: places-preview <places.sqlite> <count> <width km> <lat,lon> <lat,lon> ...")
    exit(2)
}
// One point every 25 m or so, like a real route from the routing service.
var line: [Coordinate] = []
for (a, b) in zip(stops, stops.dropFirst()) {
    let steps = max(1, Int(a.distance(to: b) / 25))
    line += (0..<steps).map { i in
        let t = Double(i) / Double(steps)
        return Coordinate(latitude: a.latitude + (b.latitude - a.latitude) * t, longitude: a.longitude + (b.longitude - a.longitude) * t)
    }
}
line.append(stops.last!)
let route = RoutePath(coordinates: line, duration: line.count > 1 ? Double(line.count) * 25 / (85 / 3.6) : 0)!
let store = try PlaceStore(url: URL(filePath: arguments[1]))
let search = CorridorSearch(store: store)
let clock = ContinuousClock()
var found: [PlaceCandidate] = []
let times = try (0..<10).map { _ in try clock.measure { found = try search.candidates(along: route, width: width * 1000) } }.sorted()
var top: [PlaceCandidate] = []
let rankTime = clock.measure { top = SuggestionRanker().top(count, of: found) }

print("\(Int(route.length / 1000)) km, \(line.count) points, \(found.count) places; search median \(times[5]), slowest \(times[9]), ranking \(rankTime)\n")
for c in top {
    let p = c.place
    print("\(TravelFormat.distance(c.distanceAhead)) · ca \(TravelFormat.duration(c.detour)) omväg · \(p.name) [\(p.kind)] \(p.score)\(p.imageFile == nil ? "" : " 📷")")
    if let summary = p.summary { print("    \(summary)") }
}
