import Foundation
import SQLite3
@testable import TravelCore

/// Builds a small place database with the same layout as the bundled one.
func makeStore(_ places: [Place]) throws -> PlaceStore {
    let url = FileManager.default.temporaryDirectory.appending(path: "places-\(UUID().uuidString).sqlite")
    var db: OpaquePointer?
    guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw PlaceStoreError.cannotOpen("test") }
    defer { sqlite3_close(db) }
    var sql = """
        CREATE TABLE places(id INTEGER PRIMARY KEY, name TEXT, category TEXT, kind TEXT, lat REAL, lon REAL, score REAL,
          summary TEXT, image_file TEXT, image_author TEXT, image_license TEXT, wiki_title TEXT, website TEXT, opening_hours TEXT, fast_food INTEGER NOT NULL);
        CREATE VIRTUAL TABLE places_rtree USING rtree(id, min_lat, max_lat, min_lon, max_lon);
        """
    for p in places {
        let c = p.coordinate
        sql += "INSERT INTO places(id,name,category,kind,lat,lon,score,opening_hours,fast_food) VALUES(\(p.id),'\(p.name)','\(p.category.rawValue)','\(p.kind)',\(c.latitude),\(c.longitude),\(p.score),\(p.openingHours.map { "'\($0)'" } ?? "NULL"),\(p.isFastFood ? 1 : 0));"
        sql += "INSERT INTO places_rtree VALUES(\(p.id),\(c.latitude),\(c.latitude),\(c.longitude),\(c.longitude));"
    }
    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw PlaceStoreError.query(String(cString: sqlite3_errmsg(db))) }
    return try PlaceStore(url: url)
}

func place(_ id: Int64, _ lat: Double, _ lon: Double, score: Double = 0.6, category: PlaceCategory = .culture, kind: String = "castle") -> Place {
    Place(id: id, name: "Plats \(id)", category: category, kind: kind, coordinate: Coordinate(latitude: lat, longitude: lon), score: score)
}

func candidate(_ id: Int64, ahead: Double = 5_000, time: TimeInterval = 240, detour: TimeInterval = 120,
               score: Double = 0.6, category: PlaceCategory = .culture, kind: String = "castle") -> PlaceCandidate {
    PlaceCandidate(place: place(id, 58, 15, score: score, category: category, kind: kind),
                   distanceAhead: ahead, offset: 500, timeAhead: time, detour: detour)
}

/// Straight north from 58°N 15°E, one point every 0.01° (about 1.1 km).
func northRoute(points: Int = 101, duration: TimeInterval = 4_000) -> RoutePath {
    RoutePath(coordinates: (0..<points).map { Coordinate(latitude: 58 + Double($0) * 0.01, longitude: 15) }, duration: duration)!
}
