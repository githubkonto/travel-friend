import Foundation

/// Writes what happens during a trip to a file on the phone, one JSON object per line, to be read afterwards with
/// `Tools/trip-log.py`. Only in debug builds: it holds the whole journey, so nothing is written by a released app.
/// Never log names of contacts, tokens, or whole error texts, since those may contain addresses with a token.
@MainActor
final class TripLog {
    static var shared: TripLog?

    static let folder = URL.applicationSupportDirectory.appending(path: "TripLog")
    private static let keptFiles = 30

    private let folder: URL
    private let queue = DispatchQueue(label: "trip-log", qos: .utility)
    private var file: FileHandle?
    private var started = 0.0
    private var waiting = Data()
    private var waitingLines = 0
    /// Runs while a file is open.
    private var health: TripHealth?

    var isOpen: Bool { file != nil }

    init(folder: URL = TripLog.folder) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }

    /// Does nothing when there is no log or no trip.
    static func write(_ event: String, _ values: @autoclosure () -> [String: Any?] = [:]) {
        guard let shared, shared.isOpen else { return }
        shared.write(event, values())
    }

    /// A file is opened when a trip is planned or started, and closed when it is over.
    func phaseChanged(to phase: String, settings: @autoclosure () -> [String: Any?]) {
        if phase == "home" {
            write("phase", ["to": phase])
            close()
            return
        }
        if file == nil { open(settings()) }
        write("phase", ["to": phase])
    }

    private func open(_ settings: [String: Any?]) {
        prune()
        let name = Date.now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)_\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
                                                locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        let url = folder.appending(path: "trip-\(name).jsonl")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        file = try? FileHandle(forWritingTo: url)
        guard file != nil else { return }
        started = ProcessInfo.processInfo.systemUptime
        write("start", ["at": Date.now.formatted(.iso8601), "settings": settings.compactMapValues { $0 }].merging(TripHealth.phone) { $1 })
        health = TripHealth { [weak self] in self?.write($0, $1) }
    }

    private func close() {
        guard let file else { return }
        health?.stop()
        health = nil
        flush()
        queue.async { try? file.close() }
        self.file = nil
    }

    func write(_ event: String, _ values: [String: Any?] = [:]) {
        guard file != nil else { return }
        var line = values.compactMapValues { $0 }
        line["e"] = event
        line["t"] = Self.rounded(ProcessInfo.processInfo.systemUptime - started, 2)
        guard JSONSerialization.isValidJSONObject(line), let data = try? JSONSerialization.data(withJSONObject: line, options: .sortedKeys) else { return }
        waiting += data + Data("\n".utf8)
        waitingLines += 1
        // Positions come every second and are gathered; everything else is saved at once, in case the app stops.
        if !["pos", "nav"].contains(event) || waitingLines >= 15 { flush() }
    }

    private func flush() {
        guard let file, !waiting.isEmpty else { return }
        let data = waiting
        waiting = Data()
        waitingLines = 0
        queue.async { try? file.write(contentsOf: data) }
    }

    private func prune() {
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix("trip-") }.sorted()
        for old in files.dropLast(Self.keptFiles - 1) { try? FileManager.default.removeItem(at: folder.appending(path: old)) }
    }

    /// Waits until everything is on disk.
    func finishWriting() { flush(); queue.sync {} }

    nonisolated static func rounded(_ value: Double, _ digits: Int = 0) -> Decimal {
        // A Double would be written with all its digits, such as 2.9199999999999999.
        value.isFinite ? Decimal(string: String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), value)) ?? 0 : 0
    }

    /// Kind and number only.
    nonisolated static func code(_ error: any Error) -> String { "\((error as NSError).domain) \((error as NSError).code)" }

    nonisolated static func milliseconds(since start: ContinuousClock.Instant) -> Int { Int((ContinuousClock.now - start) / .milliseconds(1)) }
}
