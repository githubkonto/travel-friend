import Foundation

/// Two short rising tones, made here so that no sound file is needed.
enum SignalSound {
    private static let rate = 44_100.0
    /// Loudspeakers over Bluetooth often miss the first moment, so it is silent.
    private static let silence = 0.25
    private static let tones: [(hertz: Double, length: Double)] = [(880, 0.16), (0, 0.06), (1_175, 0.24)]

    static let duration = silence + tones.reduce(0) { $0 + $1.length }

    /// Mono, 16 bits.
    static let wav: Data = {
        var samples = [Int16](repeating: 0, count: Int(silence * rate))
        for tone in tones {
            let count = Int(tone.length * rate)
            for i in 0..<count {
                let time = Double(i) / rate, angle = 2 * Double.pi * tone.hertz * time
                // Soft edges, or each tone starts and ends with a click.
                let edge = min(1, time / 0.01, (tone.length - time) / 0.04)
                // The overtone makes it carry through road noise.
                samples.append(Int16((sin(angle) * 0.6 + sin(angle * 2) * 0.2) * edge * Double(Int16.max)))
            }
        }
        var data = Data()
        func add<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); add(36 + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); add(UInt32(16)); add(UInt16(1)); add(UInt16(1))
        add(UInt32(rate)); add(UInt32(rate) * 2); add(UInt16(2)); add(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); add(bytes)
        samples.forEach(add)
        return data
    }()
}
