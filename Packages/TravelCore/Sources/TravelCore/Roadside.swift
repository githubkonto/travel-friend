import Foundation

public struct Municipality: Identifiable, Hashable, Sendable {
    /// The official code. Its first two digits are the county.
    public var id: String
    public var name: String
    public var county: String
}

/// A public charging station of at least 50 kW.
public struct Charger: Identifiable, Hashable, Sendable, Decodable {
    public var id: String
    public var name: String
    public var `operator`: String
    /// The strongest plug.
    public var kw: Int
    /// Number of fast plugs, when it is known.
    public var plugs: Int?
    public var coordinate: Coordinate

    enum CodingKeys: String, CodingKey { case id, name, `operator`, kw, plugs, lat, lon }

    public init(id: String, name: String, operator company: String = "", kw: Int, plugs: Int? = nil, coordinate: Coordinate) {
        self.id = id; self.name = name; self.operator = company; self.kw = kw; self.plugs = plugs; self.coordinate = coordinate
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: c.decode(String.self, forKey: .id), name: c.decode(String.self, forKey: .name), operator: c.decode(String.self, forKey: .operator),
                      kw: c.decode(Int.self, forKey: .kw), plugs: c.decodeIfPresent(Int.self, forKey: .plugs),
                      coordinate: Coordinate(latitude: c.decode(Double.self, forKey: .lat), longitude: c.decode(Double.self, forKey: .lon)))
    }
}

public struct Harbor: Hashable, Sendable, Decodable {
    public var name: String
    public var coordinate: Coordinate

    public init(name: String, coordinate: Coordinate) { self.name = name; self.coordinate = coordinate }
    enum CodingKeys: String, CodingKey { case name, lat, lon }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(name: c.decode(String.self, forKey: .name),
                      coordinate: Coordinate(latitude: c.decode(Double.self, forKey: .lat), longitude: c.decode(Double.self, forKey: .lon)))
    }
}

/// What the app brings along about the roadside, made by `Tools/places/build_borders.py`.
public struct Roadside: Sendable {
    private struct Border: Sendable {
        var municipality: Municipality
        var box: BoundingBox
        /// Indices in `lines`. Neighbours share the same line, so there are no gaps between them.
        var lines: [Int]
    }

    public let chargers: [Charger]
    public let harbors: [Harbor]
    private let borders: [Border]
    private let lines: [[Coordinate]]

    public init(_ data: Data) throws {
        struct Area: Decodable { var id: String; var name: String; var lines: [Int] }
        struct File: Decodable { var counties: [String: String]; var municipalities: [Area]; var lines: [[Int]]; var chargers: [Charger]; var harbors: [Harbor] }
        let file = try JSONDecoder().decode(File.self, from: data)
        let lines = file.lines.map { steps in
            var latitude = 0, longitude = 0
            return stride(from: 0, to: steps.count - 1, by: 2).map { i in
                latitude += steps[i]; longitude += steps[i + 1]
                return Coordinate(latitude: Double(latitude) / 1e5, longitude: Double(longitude) / 1e5)
            }
        }
        self.lines = lines
        chargers = file.chargers
        harbors = file.harbors
        borders = file.municipalities.compactMap { area in
            let points = area.lines.filter(lines.indices.contains).flatMap { lines[$0] }
            guard !points.isEmpty else { return nil }
            return Border(municipality: Municipality(id: area.id, name: area.name, county: file.counties[String(area.id.prefix(2))] ?? ""),
                          box: BoundingBox(containing: points, margin: 0), lines: area.lines)
        }
    }

    /// nil outside Sweden.
    public func municipality(at point: Coordinate) -> Municipality? {
        borders.first { $0.box.contains(point) && contains($0, point) }?.municipality
    }

    /// Counts the borders between the point and infinity. The lines may come in any order.
    private func contains(_ border: Border, _ point: Coordinate) -> Bool {
        var isInside = false
        for index in border.lines {
            let line = lines[index]
            for i in 1..<max(1, line.count) {
                let a = line[i - 1], b = line[i]
                if (a.latitude > point.latitude) != (b.latitude > point.latitude),
                   point.longitude < (b.longitude - a.longitude) * (point.latitude - a.latitude) / (b.latitude - a.latitude) + a.longitude {
                    isInside.toggle()
                }
            }
        }
        return isInside
    }
}

/// Notices when the car enters another municipality.
public struct BorderWatch: Sendable {
    public struct Crossing: Hashable, Sendable {
        public var municipality: Municipality
        public var entersCounty: Bool
    }

    public private(set) var current: Municipality?
    private let config: SuggestionConfig
    public init(config: SuggestionConfig = .init()) { self.config = config }

    /// - Parameters:
    ///   - here: The municipality the car is in.
    ///   - ahead: Those along the next kilometers. A road that winds along a border has another one there, and the sign waits.
    /// - Returns: A crossing, once. Never for the municipality where the trip starts.
    public mutating func update(here: Municipality?, ahead: [Municipality?]) -> Crossing? {
        guard let here, here != current else { return nil }
        guard let left = current else {
            current = here
            return nil
        }
        guard ahead.allSatisfy({ $0 == here }) else { return nil }
        current = here
        return Crossing(municipality: here, entersCounty: left.county != here.county)
    }
}
