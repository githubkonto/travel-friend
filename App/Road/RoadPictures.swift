import SwiftUI
import TravelCore

/// Pictures from road cameras. Kept in memory only, since a picture is worth something for minutes.
@MainActor
enum RoadPictures {
    private struct Key: Hashable { var url: URL; var takenAt: Date }

    private static var images: [Key: UIImage] = [:]
    private static var order: [Key] = []
    private static var loading: Set<Key> = []
    /// Not tried again for a while, so a camera without a picture does not cost data every second.
    private static var failed: [Key: Date] = [:]
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    static func isLoaded(_ camera: RoadCamera) -> Bool { images[Key(url: camera.picture, takenAt: camera.takenAt)] != nil }

    static func prefetch(_ cameras: [RoadCamera]) {
        for camera in cameras where !isLoaded(camera) { Task { _ = await image(camera.picture, takenAt: camera.takenAt) } }
    }

    static func image(_ url: URL, takenAt: Date) async -> UIImage? {
        let key = Key(url: url, takenAt: takenAt)
        if let known = images[key] { return known }
        guard !loading.contains(key), failed[key].map({ $0.timeIntervalSinceNow < -30 }) ?? true else { return nil }
        #if DEBUG
        if DeadZone.isActive { return nil }
        #endif
        loading.insert(key)
        defer { loading.remove(key) }
        guard let (data, response) = try? await session.data(from: url, delegate: nil), (response as? HTTPURLResponse)?.statusCode == 200,
              let image = await Task.detached(operation: { UIImage(data: data)?.preparingForDisplay() }).value else {
            if !Task.isCancelled { failed[key] = .now }
            return nil
        }
        images[key] = image
        order.append(key)
        if order.count > 80 { images[order.removeFirst()] = nil }
        return image
    }
}

struct RoadPicture: View {
    enum Size { case small, normal, full }
    var camera: RoadCamera
    var size = Size.normal
    @State private var image: UIImage?

    private var url: URL {
        switch size {
        case .small: camera.thumbnail ?? camera.picture
        case .normal: camera.picture
        case .full: camera.fullSize ?? camera.picture
        }
    }

    var body: some View {
        Rectangle()
            .fill(Theme.bannerSecondary)
            .overlay { if image == nil { Image(systemName: "video.fill").font(.title2).foregroundStyle(.white.opacity(0.5)) } }
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipped()
            .task(id: camera) {
                if let new = await RoadPictures.image(url, takenAt: camera.takenAt) { image = new }
            }
            .accessibilityHidden(true)
    }
}
