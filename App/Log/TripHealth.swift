import MetricKit
import Network
import UIKit

/// Follows how the phone is doing during a logged trip: battery, heat, processor, memory, connection and a screen that hangs.
@MainActor
final class TripHealth {
    private let write: (String, [String: Any?]) -> Void
    private var tasks: [Task<Void, Never>] = []
    private var observers: [any NSObjectProtocol] = []
    private let network = NWPathMonitor()

    init(write: @escaping (String, [String: Any?]) -> Void) {
        self.write = write
        UIDevice.current.isBatteryMonitoringEnabled = true
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                self?.sample()
                try? await Task.sleep(for: .seconds(30))
            }
        })
        tasks.append(Task.detached(priority: .utility) { [weak self] in
            let clock = SuspendingClock()
            while !Task.isCancelled {
                let asked = clock.now
                await MainActor.run {}
                let delay = clock.now - asked
                if delay > .milliseconds(250) { await self?.stalled(for: Int(delay / .milliseconds(1))) }
                try? await Task.sleep(for: .milliseconds(500))
            }
        })
        for (name, event) in [(UIApplication.didEnterBackgroundNotification, "background"), (UIApplication.willEnterForegroundNotification, "foreground"),
                              (UIApplication.didReceiveMemoryWarningNotification, "memoryWarning"), (UIDevice.batteryStateDidChangeNotification, "power")] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.write(event, [:])
                    self?.sample()
                }
            })
        }
        network.pathUpdateHandler = { [weak self] path in
            let kind = path.status != .satisfied ? "none" : path.usesInterfaceType(.wifi) ? "wifi" : path.usesInterfaceType(.cellular) ? "cellular" : "other"
            let saving = path.isConstrained
            Task { @MainActor in self?.write("net", ["kind": kind, "saving": saving]) }
        }
        network.start(queue: DispatchQueue(label: "trip-network", qos: .utility))
    }

    private func stalled(for milliseconds: Int) { write("stall", ["ms": milliseconds]) }

    func stop() {
        sample()
        tasks.forEach { $0.cancel() }
        observers.forEach(NotificationCenter.default.removeObserver)
        network.cancel()
    }

    private func sample() {
        let device = UIDevice.current, process = ProcessInfo.processInfo
        write("health", [
            "battery": device.batteryLevel < 0 ? nil : Int((device.batteryLevel * 100).rounded()),
            "power": ["unknown", "unplugged", "charging", "full"][min(device.batteryState.rawValue, 3)],
            "saving": process.isLowPowerModeEnabled,
            "heat": ["nominal", "fair", "serious", "critical"][min(process.thermalState.rawValue, 3)],
            "cpu": TripLog.rounded(Self.processorTime, 2),
            "mb": Self.memory.map { Int($0 / 1_048_576) },
            "light": (UIApplication.shared.connectedScenes.first as? UIWindowScene).map { TripLog.rounded($0.screen.brightness, 2) },
            "active": UIApplication.shared.applicationState != .background
        ])
    }

    static var phone: [String: Any?] {
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return ["phone": model, "ios": UIDevice.current.systemVersion,
                "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                "built": (Bundle.main.executableURL.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]) })?.contentModificationDate?.formatted(.iso8601)]
    }

    /// Seconds of processor time since the app started.
    private static var processorTime: Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }

    private static var memory: UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : nil
    }
}

/// Saves the system's own daily report on battery use, hangs and crashes. It comes about once a day, and only on a real phone.
final class SystemReports: NSObject, MXMetricManagerSubscriber {
    private let folder: URL

    init(folder: URL) {
        self.folder = folder
        super.init()
        MXMetricManager.shared.add(self)
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        for payload in payloads { save(payload.jsonRepresentation(), "metrics", payload.timeStampEnd) }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads { save(payload.jsonRepresentation(), "diagnostics", payload.timeStampEnd) }
    }

    private func save(_ data: Data, _ kind: String, _ date: Date) {
        try? data.write(to: folder.appending(path: "\(kind)-\(Int(date.timeIntervalSince1970)).json"), options: .atomic)
    }
}
