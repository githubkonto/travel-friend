import SwiftUI
import TravelCore

/// Loads pictures from Wikimedia Commons and keeps them on disk, so they can be fetched before they are needed.
enum PictureLoader {
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 32_000_000, diskCapacity: 300_000_000)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    static func url(for place: Place, width: Int = 500) -> URL? {
        guard let file = place.imageFile else { return nil }
        var url = URL(string: "https://commons.wikimedia.org/wiki/Special:FilePath")!
        url.append(path: file)
        url.append(queryItems: [URLQueryItem(name: "width", value: String(width))])
        return url
    }

    static func data(for place: Place) async -> Data? {
        #if DEBUG
        if await DeadZone.isActive { return nil }
        #endif
        guard let url = url(for: place), let (data, response) = try? await session.data(for: URLRequest(url: url), delegate: nil),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    /// Fetches pictures one at a time for places coming up, so guidance keeps its bandwidth.
    static func prefetch(_ places: [Place]) async {
        for place in places where !Task.isCancelled { _ = await data(for: place) }
    }
}

/// The place's picture, or its category tile until one has loaded.
struct PlacePicture: View {
    var place: Place
    @State private var image: UIImage?

    var body: some View {
        // The overlay keeps a wide picture from stretching the layout.
        PlaceSymbolTile(place: place)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipped()
            .task(id: place.id) {
                image = nil
                guard let data = await PictureLoader.data(for: place) else { return }
                let decoded = await Task.detached { UIImage(data: data)?.preparingForDisplay() }.value
                if !Task.isCancelled { image = decoded }
            }
            .accessibilityHidden(true)
    }
}
