import Foundation

/// Tells a real 4K picture from a smaller one that was stretched to 4K.
///
/// Stretching adds size, never detail: what 1080p can't hold simply isn't there. So where the picture has texture, this compares the
/// detail just below what 1080p holds with the detail just above it. In a stretched picture that falls off a cliff.
/// Tried on photos sent through four ways of stretching and two strengths of compression: of 312 frames stretched from 1080p, 3 passed for fine.
enum FineDetail {
    enum Look: Equatable, Sendable { case fine, coarse }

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
        let drops = drops(in: picture).sorted()
        guard drops.count >= least else { return nil }
        func at(_ share: Double) -> Float { drops[Int(Double(drops.count - 1) * share)] }
        // A quarter is enough, for only part of a picture is in focus. But it takes more than a logo.
        if at(0.25) < 0.85 { return .fine }
        // Hardly any of it reaches beyond 1080p.
        return at(0.1) > 0.95 ? .coarse : nil
    }

    /// How far detail falls beyond 1080p, in powers of ten, for each patch with texture, along its rows and its columns.
    private static func drops(in picture: Picture) -> [Float] {
        let n = side, width = picture.width, height = picture.height
        guard width >= n, height >= n, picture.luma.count >= width * height else { return [] }
        let window = (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n - 1))) }
        let weight = window.reduce(0) { $0 + $1 * $1 }
        let waves = Waves(n)
        var found: [Float] = []
        var re = [Float](repeating: 0, count: n), im = re, power = re
        picture.luma.withUnsafeBufferPointer { luma in
            for top in stride(from: 0, through: height - n, by: n) {
                for left in stride(from: 0, through: width - n, by: n) {
                    for down in [false, true] {
                        for k in 0..<n { power[k] = 0 }
                        let start = top * width + left, step = down ? width : 1, next = down ? 1 : width
                        // Two lines at a time, one as the real and one as the imaginary part. Every other pair will do.
                        for line in stride(from: 0, to: n, by: 4) {
                            var at = start + line * next
                            var a: Float = 0, b: Float = 0
                            for k in 0..<n { re[k] = Float(luma[at]); im[k] = Float(luma[at + 2 * next]); a += re[k]; b += im[k]; at += step }
                            a /= Float(n); b /= Float(n)
                            for k in 0..<n { re[k] = (re[k] - a) * window[k]; im[k] = (im[k] - b) * window[k] }
                            waves.transform(&re, &im)
                            for k in 1..<n { power[k] += re[k] * re[k] + im[k] * im[k] }
                        }
                        // Both halves together are the two lines' sum.
                        func level(_ range: Range<Int>) -> Float {
                            let sum = range.reduce(Float(0)) { $0 + power[$1] + power[n - $1] }
                            return log10(sum / Float(range.count) / 2 / Float(n / 2) / weight + 0.001)
                        }
                        // 32 of the 64 steps are what 1080p holds of a 4K picture.
                        let held = level(20..<29)
                        if held > 1 { found.append(held - level(35..<44)) }
                    }
                }
            }
        }
        return found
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
        private(set) var fine = 0, coarse = 0
        private(set) var first: Date, last: Date
        /// What it came to before it was looked at anew. It stands until the new looks say something.
        private(set) var before: Bool?
        /// The viewer knows better.
        private(set) var byHand = false

        init(at now: Date = Date()) { first = now; last = now }

        static func real(at now: Date = Date()) -> Evidence {
            var one = Evidence(at: now)
            one.before = true
            one.byHand = true
            return one
        }

        /// Providers swap what is behind a channel.
        private static let keeps: TimeInterval = 30 * 86400
        /// Longer than a break, for advertisements are often stretched on a channel that isn't.
        private static let apart: TimeInterval = 4 * 60

        mutating func add(_ look: Look, at now: Date = Date()) {
            guard !byHand else { return }
            if now.timeIntervalSince(last) > Self.keeps { let old = isReal; self = Evidence(at: now); before = old }
            if look == .fine { fine += 1 } else { coarse += 1 }
            last = now
        }

        /// True for real 4K, false for stretched. Nil while that isn't sure.
        var isReal: Bool? {
            if byHand { return before }
            // Soft scenes don't speak against fine ones. Full-screen graphics do show up sharp on a stretched channel, now and then.
            if fine >= 3, fine * 2 >= coarse { return true }
            if coarse >= 6, fine * 8 <= coarse, last.timeIntervalSince(first) >= Self.apart { return false }
            return before
        }

        /// Looks at different times agree, or the viewer said so: nothing to add for now.
        func isSettled(at now: Date = Date()) -> Bool {
            byHand || isReal != nil && fine + coarse >= 12 && last.timeIntervalSince(first) >= Self.apart && now.timeIntervalSince(last) < Self.keeps
        }

        /// Whether the check in Settings has to look again.
        func isOpen(at now: Date = Date()) -> Bool { !byHand && (isReal == nil || now.timeIntervalSince(last) > Self.keeps) }
    }
}
