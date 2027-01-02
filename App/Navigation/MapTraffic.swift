#if DEBUG
import Foundation
import MapLibre
import os

/// Counts what the map downloads, since Stadia Maps takes payment by the tile. Keeps no addresses, as they tell where the car is.
final class MapTraffic: NSObject, MLNNetworkConfigurationDelegate, Sendable {
    struct Count { var tiles = 0, other = 0 }

    private struct State { var count = Count(), isOffline = false }
    private let state = OSAllocatedUnfairLock(initialState: State())

    override init() {
        super.init()
        MLNNetworkConfiguration.sharedManager.delegate = self
    }

    /// For `-deadZone`.
    var isOffline: Bool {
        get { state.withLock { $0.isOffline } }
        set { state.withLock { $0.isOffline = newValue } }
    }

    /// The number since the last time.
    func take() -> Count {
        state.withLock { state in
            defer { state.count = Count() }
            return state.count
        }
    }

    func willSend(_ request: NSMutableURLRequest) -> NSMutableURLRequest {
        let isTile = request.url?.path.contains("/data/") == true && request.url?.pathExtension != "json"
        let isOffline = state.withLock { state in
            if !state.isOffline { if isTile { state.count.tiles += 1 } else { state.count.other += 1 } }
            return state.isOffline
        }
        if isOffline { request.url = URL(string: "https://offline.invalid") }
        return request
    }
}
#endif
