import Foundation

/// How far the trip has come. A new route on the way, after a wrong turn or an added stop, starts counting from zero,
/// but the trip goes on: what is already driven stays driven.
public struct TripProgress: Equatable, Sendable {
    /// Meters driven since the trip started.
    public private(set) var driven = 0.0
    /// Meters left to the destination.
    public private(set) var left = 0.0
    /// Meters driven before the present route began.
    public private(set) var beforeRoute = 0.0

    public init() {}

    public var total: Double { driven + left }

    /// The trip continues on another route from here.
    public mutating func changeRoute() { beforeRoute = driven }

    public mutating func update(traveled: Double, remaining: Double) {
        driven = beforeRoute + max(0, traveled)
        left = max(0, remaining)
    }
}

/// Something to mark on a line that shows the whole trip.
public struct TripMark: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case stop(String)
        case incident(RoadIncident.Kind, isSerious: Bool)
        case ferry
        case restArea
        case charger
        case camera
        case speedCamera

        /// The most important first, for when there is no room for all.
        var order: Int {
            switch self {
            case .stop: 0
            case .incident(_, isSerious: true): 1
            case .ferry: 2
            case .incident: 3
            case .restArea, .charger: 4
            case .camera: 5
            case .speedCamera: 6
            }
        }
    }

    public var id: String
    public var kind: Kind
    /// Meters from the start of the trip.
    public var start: Double

    public init(id: String, kind: Kind, start: Double) { self.id = id; self.kind = kind; self.start = start }
}

public extension TripProgress {
    /// What is left to pass, in driving order.
    /// - Parameters:
    ///   - stops: Stops before the destination, by meters along the present route.
    ///   - overview: What is known along the present route.
    func marks(stops: [(name: String, start: Double)], overview: RoadOverview) -> [TripMark] {
        var marks = stops.enumerated().map { TripMark(id: "stop\($0.offset)", kind: .stop($0.element.name), start: beforeRoute + $0.element.start) }
        marks += overview.cameras.map { TripMark(id: "camera\($0.item.id)-\($0.pass)", kind: .camera, start: beforeRoute + $0.start) }
        marks += overview.speedCameras.map { TripMark(id: "speed\($0.item.id)-\($0.pass)", kind: .speedCamera, start: beforeRoute + $0.start) }
        marks += overview.ferries.map { TripMark(id: "ferry\($0.item.id)", kind: .ferry, start: beforeRoute + $0.start) }
        marks += overview.restAreas.filter { $0.item.isOpen && !$0.item.isAcross }.map { TripMark(id: "rest\($0.item.id)", kind: .restArea, start: beforeRoute + $0.start) }
        marks += overview.chargers.map { TripMark(id: "charger\($0.item.id)", kind: .charger, start: beforeRoute + $0.start) }
        marks = marks.filter { $0.start > driven }
        // A road work is not passed until its end.
        marks += overview.incidents.filter { beforeRoute + $0.end > driven }.map {
            TripMark(id: "incident\($0.item.id)-\($0.pass)", kind: .incident($0.item.kind, isSerious: $0.item.isSerious), start: max(driven, beforeRoute + $0.start))
        }
        return marks.filter { $0.start < total }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    /// Where on a line of `length` points something `meters` into the trip belongs.
    func offset(of meters: Double, length: Double) -> Double {
        total > 0 ? min(max(meters / total, 0), 1) * length : 0
    }

    /// Places symbols of `size` points on a line of `length` points so that none cover each other or the car.
    /// A symbol just ahead of the car is moved forward to be seen. Where it is crowded the most important one is kept.
    func place(_ marks: [TripMark], length: Double, size: Double) -> [(mark: TripMark, offset: Double)] {
        let nearest = offset(of: driven, length: length) + size
        var placed: [(mark: TripMark, offset: Double)] = []
        for mark in marks.sorted(by: { ($0.kind.order, $0.start) < ($1.kind.order, $1.start) }) {
            let offset = max(offset(of: mark.start, length: length), nearest)
            guard offset <= length, placed.allSatisfy({ abs($0.offset - offset) >= size }) else { continue }
            placed.append((mark, offset))
        }
        return placed.sorted { $0.offset < $1.offset }
    }
}
