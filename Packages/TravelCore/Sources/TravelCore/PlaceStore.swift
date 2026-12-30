import Foundation
import SQLite3

public enum PlaceStoreError: Error, Equatable {
    case cannotOpen(String)
    case query(String)
}

/// Read-only access to the bundled place database. Safe to use from any thread.
public final class PlaceStore: @unchecked Sendable {
    private let lock = NSLock()
    private var db: OpaquePointer?
    private var boxQuery: OpaquePointer?

    private static let sql = """
        SELECT p.id, p.name, p.category, p.kind, p.lat, p.lon, p.score, p.summary, p.image_file,
               p.image_author, p.image_license, p.wiki_title, p.website, p.opening_hours, p.fast_food
        FROM places_rtree r JOIN places p ON p.id = r.id
        WHERE r.max_lat >= ?1 AND r.min_lat <= ?2 AND r.max_lon >= ?3 AND r.min_lon <= ?4 AND (p.score >= ?5 OR p.category = 'food')
          AND (p.fast_food = 0 OR ?6)
        """

    public init(url: URL) throws {
        // immutable=1 skips locking and journal checks; the bundled file never changes.
        let uri = url.absoluteString + "?immutable=1"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            sqlite3_close_v2(db)
            db = nil
            throw PlaceStoreError.cannotOpen(message)
        }
        guard sqlite3_prepare_v2(db, Self.sql, -1, &boxQuery, nil) == SQLITE_OK else {
            let message = String(cString: sqlite3_errmsg(db))
            sqlite3_close_v2(db)
            db = nil
            throw PlaceStoreError.query(message)
        }
    }

    deinit {
        sqlite3_finalize(boxQuery)
        sqlite3_close_v2(db)
    }

    /// - Parameter minimumScore: Not for food, whose score only says a part: being open and close to the road counts as well.
    public func places(in box: BoundingBox, minimumScore: Double = 0,
                       categories: Set<PlaceCategory> = Set(PlaceCategory.allCases), fastFood: Bool = false) throws -> [Place] {
        lock.lock()
        defer { lock.unlock() }
        guard let q = boxQuery else { return [] }
        sqlite3_reset(q)
        defer { sqlite3_reset(q) }
        for (i, value) in [box.minLatitude, box.maxLatitude, box.minLongitude, box.maxLongitude, minimumScore].enumerated() {
            sqlite3_bind_double(q, Int32(i + 1), value)
        }
        sqlite3_bind_int(q, 6, fastFood ? 1 : 0)
        var result: [Place] = []
        while true {
            let code = sqlite3_step(q)
            if code == SQLITE_DONE { return result }
            guard code == SQLITE_ROW else { throw PlaceStoreError.query(String(cString: sqlite3_errmsg(db))) }
            guard let category = text(q, 2).flatMap(PlaceCategory.init), categories.contains(category) else { continue }
            let coordinate = Coordinate(latitude: sqlite3_column_double(q, 4), longitude: sqlite3_column_double(q, 5))
            // R*Tree boxes are rounded outwards, so check the real position.
            guard box.contains(coordinate) else { continue }
            result.append(Place(
                id: sqlite3_column_int64(q, 0), name: text(q, 1) ?? "", category: category, kind: text(q, 3) ?? "",
                coordinate: coordinate, score: sqlite3_column_double(q, 6), summary: text(q, 7),
                imageFile: text(q, 8), imageAuthor: text(q, 9), imageLicense: text(q, 10),
                wikipediaTitle: text(q, 11), website: text(q, 12), openingHours: text(q, 13),
                isFastFood: sqlite3_column_int(q, 14) != 0))
        }
    }

    private func text(_ q: OpaquePointer, _ column: Int32) -> String? {
        sqlite3_column_text(q, column).map { String(cString: $0) }
    }
}
