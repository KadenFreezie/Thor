import Foundation

/// What the player says for a moment once it is clear whether a channel's 4K or 1080p is real.
struct Verdict: Equatable, Sendable {
    let real: Bool
    let title, note: String
}

/// Tells a real 4K or 1080p picture from a smaller one that was stretched to that size.
///
/// Stretching adds size, never detail: what 1080p can't hold simply isn't there. So where the picture has texture, this compares the
/// detail just below what 1080p holds with the detail just above it. In a stretched picture that falls off a cliff.
/// Tried on photos sent through four ways of stretching and two strengths of compression: of 312 frames stretched from 1080p, 3 passed for fine.
enum FineDetail {
    enum Look: Equatable, Sendable {
        /// More, or no more, than 1080p holds.
        /// Above zero, `low` leans to no more than 720p holds.
        case fine, coarse(low: Float? = nil)
        /// For a picture sent as 1080p: above zero leans to stretched, `hd` from 720p or less, `sd` from less than that.
        case scored(hd: Float, sd: Float)
    }

    /// The middle of a picture at its own size, brightness only.
    struct Picture: Sendable {
        let width, height: Int
        let luma: [UInt8]
    }

    private static let side = 128
    /// Patches with texture that it takes to say anything.
    private static let least = 16

    /// Nil when the picture is too soft, dark or empty to tell.
    static func look(_ picture: Picture) -> Look? {
        // The middle 70 percent of what was sent.
        switch picture.width {
        case 2400...: return look4K(picture)
        case 1250...1400: return lookHD(picture)
        default: return nil
        }
    }

    private static func look4K(_ picture: Picture) -> Look? {
        func low() -> Float? { slope(of: picture, every: side, texture: 10..<14, coarse: 2).map { score($0, lowWeights, lowBase) } }
        let drops = drops(in: picture).sorted()
        guard drops.count >= least else {
            // Made from SD, hardly anything is left near 1080p. A soft scene looks a little like that too, so it takes a clear score.
            return low().flatMap { $0 > 1 ? .coarse(low: $0) : nil }
        }
        func at(_ share: Double) -> Float { drops[Int(Double(drops.count - 1) * share)] }
        // A quarter is enough, for only part of a picture is in focus. But it takes more than a logo.
        if at(0.25) < 0.85 { return .fine }
        // Hardly any of it reaches beyond 1080p.
        return at(0.1) > 0.95 ? .coarse(low: low()) : nil
    }

    /// How far detail falls beyond 1080p, in powers of ten, for each patch with texture, along its rows and its columns.
    private static func drops(in picture: Picture) -> [Float] {
        var found: [Float] = []
        // 32 of the 64 steps are what 1080p holds of a 4K picture.
        spectra(of: picture, every: side) { _, level in
            let held = level(20..<29)
            if held > 1 { found.append(held - level(35..<44)) }
        }
        return found
    }

    // MARK: 1080p

    /// 720p is two thirds of 1080p, too close for a single drop to show it. So this weighs the whole slope from coarse to fine, along rows and
    /// along columns. The weights were learned from photos shrunk, stretched and compressed in many ways, 1080i among them, and tried on others.
    private static func lookHD(_ picture: Picture) -> Look? {
        guard let slope = slope(of: picture, every: side / 2, texture: 22..<26, coarse: 3) else { return nil }
        return .scored(hd: score(slope, hdWeights, hdBase), sd: score(slope, sdWeights, sdBase))
    }

    /// How detail falls from coarse to fine in 14 steps, along rows and then along columns, where there is texture of a certain size.
    /// Measured from the first `coarse` steps, whose own level comes last.
    private static func slope(of picture: Picture, every step: Int, texture: Range<Int>, coarse: Int) -> [Float]? {
        let bands = 14
        var sums = [[Float]](repeating: [Float](repeating: 0, count: bands + 1), count: 2), counts = [0, 0]
        spectra(of: picture, every: step) { down, level in
            guard level(texture) > 0.7 else { return }
            let levels = (0..<bands).map { level(6 + 4 * $0..<10 + 4 * $0) }, ground = levels[..<coarse].reduce(0, +) / Float(coarse)
            let i = down ? 1 : 0
            for k in 0..<bands { sums[i][k] += levels[k] - ground }
            sums[i][bands] += ground
            counts[i] += 1
        }
        guard counts[0] >= 8, counts[1] >= 8 else { return nil }
        return sums[0].map { $0 / Float(counts[0]) } + sums[1].map { $0 / Float(counts[1]) }
    }

    private static func score(_ slope: [Float], _ weights: [Float], _ base: Float) -> Float { zip(slope, weights).reduce(base) { $0 + $1.0 * $1.1 } }

    private static let lowWeights: [Float] = [-2.5889, 2.5889, 0.2464, -0.7382, -1.6274, -0.7353, -0.3079, -2.3424, -4.2057, -3.1344, 0.0398, 3.2574, 2.3126, 2.2398, -0.9256, -9.2525, 9.2525, -3.0327, -4.8286, -2.3565, 1.0983, 0.4367, -1.9638, -3.6507, -2.9170, -0.6259, 2.0219, 3.9926, 4.8203, -0.1612]
    private static let lowBase: Float = -2.5947
    private static let hdWeights: [Float] = [-3.4992, -7.9441, 4.7626, 2.5749, 1.4823, 0.0969, -2.1046, -2.2669, -3.8675, -2.4246, 1.9542, 2.8264, -0.7505, -3.3696, -1.8964, -3.0906, 5.8022, 3.0340, -0.1009, 4.0438, 1.6469, 0.2527, -0.9689, -3.0936, -2.2749, 0.3921, 0.6300, 0.6676, -1.0771, 0.8298]
    private static let hdBase: Float = -10.0375
    private static let sdWeights: [Float] = [-7.1148, -6.6113, 9.0223, 7.4318, -2.2986, -5.7343, -7.8854, -7.1069, -1.4961, -0.7473, 0.1546, 3.3597, 4.5364, -1.0661, -1.9598, -6.9798, 3.4626, 7.4125, 2.0299, 2.3397, -1.9305, -3.3049, -1.8532, 0.6883, 1.3675, 0.6179, 1.4665, -0.6051, -3.6420, 1.0836]
    private static let sdBase: Float = -13.3447

    // MARK: Detail by size

    /// Calls `each` for every patch, for its rows and then its columns, with the amount of detail in a range of sizes, in powers of ten.
    private static func spectra(of picture: Picture, every step: Int, each: (_ down: Bool, _ level: (Range<Int>) -> Float) -> Void) {
        let n = side, width = picture.width, height = picture.height
        guard width >= n, height >= n, picture.luma.count >= width * height else { return }
        let window = (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n - 1))) }
        let weight = window.reduce(0) { $0 + $1 * $1 }
        let waves = Waves(n)
        var re = [Float](repeating: 0, count: n), im = re, power = re
        picture.luma.withUnsafeBufferPointer { luma in
            for top in stride(from: 0, through: height - n, by: step) {
                for left in stride(from: 0, through: width - n, by: step) {
                    for down in [false, true] {
                        for k in 0..<n { power[k] = 0 }
                        let start = top * width + left, along = down ? width : 1, next = down ? 1 : width
                        // Two lines at a time, one as the real and one as the imaginary part. Every other line will do.
                        for line in stride(from: 0, to: n, by: 4) {
                            var at = start + line * next
                            var a: Float = 0, b: Float = 0
                            for k in 0..<n { re[k] = Float(luma[at]); im[k] = Float(luma[at + 2 * next]); a += re[k]; b += im[k]; at += along }
                            a /= Float(n); b /= Float(n)
                            for k in 0..<n { re[k] = (re[k] - a) * window[k]; im[k] = (im[k] - b) * window[k] }
                            waves.transform(&re, &im)
                            for k in 1..<n { power[k] += re[k] * re[k] + im[k] * im[k] }
                        }
                        // Both halves together are the two lines' sum.
                        each(down) { range in
                            let sum = range.reduce(Float(0)) { $0 + power[$1] + power[n - $1] }
                            return log10(sum / Float(range.count) / 2 / Float(n / 2) / weight + 0.001)
                        }
                    }
                }
            }
        }
    }

    /// The size of each wave in a short line of samples.
    private struct Waves {
        private let n: Int
        private let turned: [Int]
        private let cosine, sine: [Float]

        init(_ n: Int) {
            self.n = n
            let bits = n.trailingZeroBitCount
            turned = (0..<n).map { i in (0..<bits).reduce(0) { $0 | ((i >> $1) & 1) << (bits - 1 - $1) } }
            cosine = (0..<n / 2).map { Float(cos(2 * Double.pi * Double($0) / Double(n))) }
            sine = (0..<n / 2).map { Float(-sin(2 * Double.pi * Double($0) / Double(n))) }
        }

        func transform(_ re: inout [Float], _ im: inout [Float]) {
            for i in 0..<n where turned[i] > i { re.swapAt(i, turned[i]); im.swapAt(i, turned[i]) }
            var half = 1
            while half < n {
                let stride = n / (2 * half)
                for start in Swift.stride(from: 0, to: n, by: 2 * half) {
                    for k in 0..<half {
                        let c = cosine[k * stride], s = sine[k * stride], i = start + k, j = i + half
                        let x = re[j] * c - im[j] * s, y = re[j] * s + im[j] * c
                        re[j] = re[i] - x; im[j] = im[i] - y
                        re[i] += x; im[i] += y
                    }
                }
                half *= 2
            }
        }
    }

    // MARK: Scenes

    /// A picture in 16 by 9 squares, to tell a new scene from one that was looked at already.
    static func sketch(_ picture: Picture) -> [Float] {
        let w = picture.width / 16, h = picture.height / 9
        guard w > 0, h > 0, picture.luma.count >= picture.width * picture.height else { return [] }
        return (0..<144).map { i in
            let left = i % 16 * w, top = i / 16 * h
            var sum = 0, count = 0
            for y in stride(from: top, to: top + h, by: 4) { for x in stride(from: left, to: left + w, by: 4) { sum += Int(picture.luma[y * picture.width + x]); count += 1 } }
            return Float(sum) / Float(count)
        }
    }

    /// A still picture, such as a channel that is off the air, has one thing to say however long it is looked at.
    static func isNew(_ sketch: [Float], after last: [Float]) -> Bool {
        guard sketch.count == last.count, !last.isEmpty else { return true }
        return zip(sketch, last).reduce(Float(0)) { $0 + abs($1.0 - $1.1) } / Float(last.count) > 2
    }

    // MARK: Adding up

    /// What all the looks at one channel come to.
    struct Evidence: Codable, Equatable, Sendable {
        /// Looks at a picture sent as 1080p, and their scores together.
        struct Scores: Codable, Equatable, Sendable { var count = 0, hd: Float = 0, sd: Float = 0 }

        private(set) var fine = 0, coarse = 0
        private(set) var scores: Scores?
        /// The coarse looks' scores for 720p and less, together.
        private(set) var low: Float?
        private(set) var first: Date, last: Date
        /// What it came to before it was looked at anew. It stands until the new looks say something.
        private(set) var stood: Int?
        /// The viewer knows better.
        private(set) var byHand = false

        init(at now: Date = Date()) { first = now; last = now }

        static func real(_ lines: Int, at now: Date = Date()) -> Evidence {
            var one = Evidence(at: now)
            one.stood = lines
            one.byHand = true
            if lines < 2000 { one.scores = Scores() }
            return one
        }

        /// Providers swap what is behind a channel.
        private static let keeps: TimeInterval = 30 * 86400
        /// Longer than a break, for advertisements are often stretched on a channel that isn't.
        private static let apart: TimeInterval = 4 * 60

        /// About a picture sent as 1080p, rather than as 4K.
        var isHD: Bool { scores != nil }

        mutating func add(_ look: Look, at now: Date = Date()) {
            var hd = false
            if case .scored = look { hd = true }
            if fine + coarse + (scores?.count ?? 0) > 0 || byHand, hd != isHD {
                // It is sent in another size now.
                self = Evidence(at: now)
            }
            guard !byHand else { return }
            if now.timeIntervalSince(last) > Self.keeps { let old = lines; self = Evidence(at: now); stood = old }
            switch look {
            case .fine: fine += 1
            case .coarse(let low):
                coarse += 1
                self.low = (self.low ?? 0) + (low ?? 0)
            case .scored(let hd, let sd):
                var all = scores ?? Scores()
                all.count += 1
                all.hd += hd
                all.sd += sd
                scores = all
            }
            last = now
        }

        /// How many lines of picture there really are: 2160, 1080, 720 or 480. Nil while that isn't sure.
        var lines: Int? { lines(asked: false) }

        /// Someone who asks about what they are watching sees an advertisement for what it is, so nothing waits for one to pass.
        func lines(asked: Bool) -> Int? {
            if byHand { return stood }
            let long = asked || last.timeIntervalSince(first) >= Self.apart
            if let scores, scores.count > 0 {
                let hd = scores.hd / Float(scores.count), sd = scores.sd / Float(scores.count)
                guard scores.count >= 12 else { return stood }
                if hd > 0.3, long { return sd > 0.3 ? 480 : 720 }
                return hd < -0.3 ? 1080 : stood
            }
            // Soft scenes don't speak against fine ones. Full-screen graphics do show up sharp on a stretched channel, now and then.
            if fine >= 3, fine * 2 >= coarse { return 2160 }
            if coarse >= 6, fine * 8 <= coarse, long { return (low ?? 0) / Float(coarse) > 0.5 ? 720 : 1080 }
            return stood
        }

        /// True for what it is sent as, false for stretched. Nil while that isn't sure.
        var isReal: Bool? { lines.map { $0 == (isHD ? 1080 : 2160) } }

        /// Looks at different times agree, or the viewer said so: nothing to add for now.
        func isSettled(at now: Date = Date()) -> Bool {
            byHand || lines != nil && fine + coarse + (scores?.count ?? 0) >= 12 && last.timeIntervalSince(first) >= Self.apart
                && now.timeIntervalSince(last) < Self.keeps
        }

        /// Whether the check in Settings has to look again.
        func isOpen(at now: Date = Date()) -> Bool { !byHand && (lines == nil || now.timeIntervalSince(last) > Self.keeps) }
    }
}
