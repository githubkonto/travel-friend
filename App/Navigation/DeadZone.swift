#if DEBUG
import Foundation

/// `-deadZone 10,60` takes away the connection from 10 to 60 seconds after the trip starts. From 0 it starts with the app.
@MainActor
enum DeadZone {
    private(set) static var isActive = false
    /// Told when the connection goes (true) and comes back, for engines that do their own networking.
    static var onChange: ((Bool) -> Void)?
    private static var hasStarted = false

    static var requested: ClosedRange<Double>? {
        let parts = (UserDefaults.standard.string(forKey: "deadZone") ?? "").split(separator: ",").compactMap { Double($0) }
        return parts.count == 2 && parts[0] <= parts[1] ? parts[0]...parts[1] : nil
    }

    static func start() {
        guard let requested, !hasStarted else { return }
        hasStarted = true
        if requested.lowerBound == 0 { set(true) }
        Task {
            try? await Task.sleep(for: .seconds(requested.lowerBound))
            set(true)
            try? await Task.sleep(for: .seconds(requested.upperBound - requested.lowerBound))
            set(false)
        }
    }

    private static func set(_ active: Bool) {
        isActive = active
        onChange?(active)
        print("dead zone:", active ? "offline" : "online", Date.now.formatted(date: .omitted, time: .standard))
    }
}
#endif
