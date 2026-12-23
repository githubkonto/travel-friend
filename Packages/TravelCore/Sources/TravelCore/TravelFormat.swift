import Foundation

/// Short distances and times for glancing at. Swedish units and decimal comma.
public enum TravelFormat {
    public static func distance(_ meters: Double) -> String {
        let m = max(0, meters)
        switch m {
        case ..<100: return "\(Int((m / 10).rounded()) * 10) m"
        case ..<975: return "\(Int((m / 50).rounded()) * 50) m"
        case ..<9_950:
            let tenths = Int((m / 100).rounded())
            return tenths % 10 == 0 ? "\(tenths / 10) km" : "\(tenths / 10),\(tenths % 10) km"
        default: return "\(Int((m / 1000).rounded())) km"
        }
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, seconds)
        if s < 55 { return "\(Int((s / 10).rounded()) * 10) s" }
        let minutes = Int((s / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) tim" : "\(minutes / 60) tim \(minutes % 60) min"
    }
}
