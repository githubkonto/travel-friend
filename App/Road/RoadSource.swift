import Foundation
import TravelCore

/// Where road information comes from.
protocol RoadSource: Sendable {
    /// The last answer and when it was fetched, if there is one on the phone.
    func saved(_ feed: RoadFeed) async -> (data: Data, date: Date)?
    func fetch(_ feed: RoadFeed) async throws -> Data
}

/// Downloads open data from Trafikverket and SMHI and keeps the latest answers on the phone.
struct RoadDownloader: RoadSource {
    private let key: String
    private let session: URLSession
    private let folder = URL.cachesDirectory.appending(path: "Road")

    /// Returns nil without a key.
    init?() {
        key = (Bundle.main.object(forInfoDictionaryKey: "TrafikverketKey") as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 90
        session = URLSession(configuration: configuration)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(_ feed: RoadFeed) -> URL { folder.appending(path: "\(feed.rawValue).json") }

    func saved(_ feed: RoadFeed) async -> (data: Data, date: Date)? {
        let file = file(feed)
        guard let date = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
              let data = try? Data(contentsOf: file) else { return nil }
        return (data, date)
    }

    func fetch(_ feed: RoadFeed) async throws -> Data {
        #if DEBUG
        if await DeadZone.isActive { throw URLError(.notConnectedToInternet) }
        #endif
        let (data, response) = try await session.data(for: feed.request(key: key), delegate: nil)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        // Saved only when it can be read, so an error answer never replaces good data.
        var test = RoadInfo()
        try test.read(data, from: feed)
        try? data.write(to: file(feed), options: .atomic)
        return data
    }
}
