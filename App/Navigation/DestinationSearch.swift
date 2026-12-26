import Foundation
import TravelCore

struct SearchHit: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var detail: String
}

/// Destination search with the Mapbox Search Box API.
actor DestinationSearch {
    private let token = Bundle.main.object(forInfoDictionaryKey: "MBXAccessToken") as? String ?? ""
    /// Mapbox bills per session: all suggestions up to a chosen result share one.
    private var session = UUID().uuidString
    private let base = URL(string: "https://api.mapbox.com/search/searchbox/v1")!

    func suggestions(for text: String, near: Coordinate?) async throws -> [SearchHit] {
        var items = [sessionItem, URLQueryItem(name: "q", value: text), URLQueryItem(name: "language", value: "sv"),
                     URLQueryItem(name: "country", value: "se"), URLQueryItem(name: "limit", value: "8")]
        if let near { items.append(URLQueryItem(name: "proximity", value: "\(near.longitude),\(near.latitude)")) }
        let answer: Suggestions = try await get(base.appending(path: "suggest"), items)
        return answer.suggestions.filter { !["category", "brand"].contains($0.feature_type) }
            .map { SearchHit(id: $0.mapbox_id, name: $0.name, detail: $0.full_address ?? $0.place_formatted ?? "") }
    }

    func stop(for hit: SearchHit) async throws -> Stop? {
        let answer: Retrieved = try await get(base.appending(path: "retrieve/\(hit.id)"), [sessionItem])
        session = UUID().uuidString
        guard let c = answer.features.first?.geometry.coordinates, c.count >= 2 else { return nil }
        return Stop(name: hit.name, detail: hit.detail, coordinate: Coordinate(latitude: c[1], longitude: c[0]))
    }

    /// Where a saved address is, or nil when Mapbox only knows something similar.
    func coordinate(of address: PostalAddress) async throws -> Coordinate? {
        let country = address.countryCode.isEmpty ? "se" : address.countryCode.lowercased()
        let answer: Retrieved = try await get(base.appending(path: "forward"), [
            URLQueryItem(name: "q", value: address.searchText), URLQueryItem(name: "language", value: "sv"),
            URLQueryItem(name: "country", value: country), URLQueryItem(name: "types", value: "address"), URLQueryItem(name: "limit", value: "5")])
        let same = answer.features.first { feature in
            guard let found = feature.properties else { return false }
            return address.isSame(street: found.name, postcode: found.context?.postcode?.name,
                                  towns: [found.context?.place, found.context?.locality].compactMap { $0?.name })
        }
        guard let c = same?.geometry.coordinates, c.count >= 2 else { return nil }
        return Coordinate(latitude: c[1], longitude: c[0])
    }

    private var sessionItem: URLQueryItem { URLQueryItem(name: "session_token", value: session) }

    private func get<T: Decodable>(_ url: URL, _ items: [URLQueryItem]) async throws -> T {
        let url = url.appending(queryItems: items + [URLQueryItem(name: "access_token", value: token)])
        #if DEBUG
        if await DeadZone.isActive { throw URLError(.notConnectedToInternet) }
        #endif
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url), delegate: nil)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private struct Suggestions: Decodable {
        struct Item: Decodable {
            var mapbox_id: String, name: String, feature_type: String
            var full_address: String?, place_formatted: String?
        }
        var suggestions: [Item]
    }
    private struct Retrieved: Decodable {
        struct Feature: Decodable { var geometry: Geometry; var properties: Properties? }
        struct Geometry: Decodable { var coordinates: [Double] }
        struct Properties: Decodable { var name: String; var context: Context? }
        struct Context: Decodable { var postcode: Part?, place: Part?, locality: Part? }
        struct Part: Decodable { var name: String }
        var features: [Feature]
    }
}
