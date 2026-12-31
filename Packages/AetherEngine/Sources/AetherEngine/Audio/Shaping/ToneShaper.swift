import Foundation

/// Added for Thor: a fixed gain and a ten band equalizer, run on the samples before the shaping graph, so that the
/// graph's limiter holds whatever they lift. In Swift, so that it asks nothing of the FFmpeg build.
struct ToneShaper {
    /// The middle of each band, in Hz: the ones VLC's equalizer has, so that a tone sounds alike on both.
    static let frequencies: [Double] = [60, 170, 310, 600, 1_000, 3_000, 6_000, 12_000, 14_000, 16_000]

    /// One peaking filter (Audio EQ Cookbook).
    struct Band {
        let b0, b1, b2, a1, a2: Double

        init(frequency: Double, gainDB: Double, sampleRate: Double) {
            let a = pow(10, gainDB / 40), w = 2 * Double.pi * frequency / sampleRate
            let alpha = sin(w) / (2 * 1.41), a0 = 1 + alpha / a
            b0 = (1 + alpha * a) / a0
            b1 = -2 * cos(w) / a0
            b2 = (1 - alpha * a) / a0
            a1 = b1
            a2 = (1 - alpha / a) / a0
        }
    }

    private let gain: Double
    private let bands: [Band]
    private let channels: Int
    /// Two values for each band of each channel.
    private var state: [Double]

    /// Nil when there is nothing to do.
    init?(gainDB: Double, bandsDB: [Double], sampleRate: Int, channels: Int) {
        let bands = zip(Self.frequencies, bandsDB).compactMap { frequency, db -> Band? in
            guard db != 0, frequency < Double(sampleRate) * 0.45 else { return nil }
            return Band(frequency: frequency, gainDB: db, sampleRate: Double(sampleRate))
        }
        guard channels > 0, gainDB != 0 || !bands.isEmpty else { return nil }
        gain = pow(10, gainDB / 20)
        self.bands = bands
        self.channels = channels
        state = [Double](repeating: 0, count: 2 * bands.count * channels)
    }

    mutating func reset() {
        for i in state.indices { state[i] = 0 }
    }

    /// Interleaved samples, changed where they are.
    mutating func process(_ samples: UnsafeMutablePointer<Float>, frames: Int) {
        let channels = channels, gain = gain, bands = bands
        state.withUnsafeMutableBufferPointer { state in
            for channel in 0..<channels {
                var i = channel
                for _ in 0..<frames {
                    var x = Double(samples[i]) * gain
                    var at = 2 * bands.count * channel
                    for band in bands {
                        let y = band.b0 * x + state[at]
                        state[at] = band.b1 * x - band.a1 * y + state[at + 1]
                        state[at + 1] = band.b2 * x - band.a2 * y
                        x = y
                        at += 2
                    }
                    samples[i] = Float(x)
                    i += channels
                }
            }
        }
    }
}
