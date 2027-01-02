#if DEBUG
import Foundation
import TravelCore

/// Where `StadiaBackend` gets its routes.
@MainActor
protocol RouteSource {
    /// The best route first. Only positions are sent, never the names of stops.
    func routes(from origin: Coordinate, to stops: [Coordinate], course: Double?, alternatives: Int) async throws -> [ValhallaRoute]
}

@MainActor
final class StadiaRoutes: RouteSource {
    /// Requests since the last time it was set to zero. Each costs 20 credits.
    var count = 0
    private let key: String
    private let session: URLSession

    init(key: String) {
        self.key = key
        let settings = URLSessionConfiguration.ephemeral
        settings.waitsForConnectivity = false
        session = URLSession(configuration: settings)
    }

    func routes(from origin: Coordinate, to stops: [Coordinate], course: Double?, alternatives: Int) async throws -> [ValhallaRoute] {
        if DeadZone.isActive { throw URLError(.notConnectedToInternet) }
        count += 1
        let request = try ValhallaRoute.request(from: origin, to: stops, course: course, alternatives: alternatives, key: key)
        let (data, response) = try await session.data(for: request, delegate: nil)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // A long route takes a while to read.
        return try await Task.detached { try ValhallaRoute.routes(from: data, status: status) }.value
    }
}
#endif
