import Foundation

/// How much later or earlier subtitles have to come, going by where there is sound in the dialogue channel and where there are lines.
enum SubtitleSync {
    /// How long one measure of loudness lasts, in seconds.
    static let step = 0.1

    /// `loudness` is by the number of the step in the film. `lines` are the times of the subtitles as their file has them.
    /// Seconds to add to them, or nil where it can't be told.
    static func delay(loudness: [Int: Float], lines: [(from: Double, to: Double)], most: Double = 10) -> Double? {
        guard loudness.count >= 200 else { return nil }
        let at = loudness.keys.sorted()
        // In decibels, and none quieter than silence in a film.
        let heard = at.map { max(-60, 20 * log10(Double(max(loudness[$0] ?? 0, 0.000001)))) }
        let mean = heard.reduce(0, +) / Double(heard.count)
        let off = heard.map { $0 - mean }
        let spread = off.reduce(0) { $0 + $1 * $1 }
        guard spread > 0, let first = at.first, let last = at.last else { return nil }
        let room = Int(most / step)
        let low = first - room, size = last + room - low + 1
        var said = [Bool](repeating: false, count: size)
        for line in lines {
            let from = max(0, Int((line.from / step).rounded()) - low), to = min(size, Int((line.to / step).rounded()) - low)
            if from < to { for i in from..<to { said[i] = true } }
        }
        var scores: [Double] = []
        for shift in -room...room {
            var sum = 0.0, on = 0
            for (i, place) in at.enumerated() where said[place - shift - low] { sum += off[i]; on += 1 }
            // All lines or none says nothing.
            guard on > 20, on < at.count - 20 else { scores.append(-1); continue }
            let share = Double(on) / Double(at.count)
            scores.append(sum / (spread * Double(at.count) * share * (1 - share)).squareRoot())
        }
        guard let best = scores.indices.max(by: { scores[$0] < scores[$1] }), scores[best] > 0.2,
              // At the edge the right place may well lie beyond it.
              best > 0, best < scores.count - 1 else { return nil }
        return Double(best - room) * step
    }
}
