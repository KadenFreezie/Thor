import Foundation

/// Something the viewer wants to be told about when it starts: a programme on a channel, or a game.
struct Reminder: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    /// Nil for a game, whose channel is looked up when it starts.
    var channel: Playable?

    static func id(_ channel: Playable, _ start: Date) -> String { "\(channel.id)|\(Int(start.timeIntervalSince1970))" }

    init(_ programme: Programme, on channel: Playable) {
        id = Self.id(channel, programme.start)
        title = programme.title
        start = programme.start
        end = programme.end
        self.channel = channel
    }

    /// The same reminder for a channel that is now known by another ID.
    func moved(to channel: Playable) -> Reminder {
        Reminder(Programme(title: title, summary: nil, start: start, end: end), on: channel)
    }

    init(_ game: Game) {
        id = game.id
        title = game.sides.count == 2 ? game.sides.map(\.team.short).joined(separator: " at ") : game.title
        start = game.start
        end = game.end
    }

    private static let trial = "test|"

    /// For trying out how a game's reminder looks and works. Comes up after `wait` seconds, whatever `early` is set to.
    init(testing game: Game?, at now: Date, early: Int, wait: Double = 10) {
        // An ID of its own, so that a real reminder for the same game stays.
        id = Self.trial + (game?.id ?? "")
        let teams = game.map { $0.sides.count == 2 ? $0.sides.map(\.team.short).joined(separator: " at ") : $0.title }
        title = "Test: \(teams ?? "your next game")"
        start = now.addingTimeInterval(wait + Double(early) * 60)
        end = start.addingTimeInterval(300)
    }

    /// The game to look for, for a reminder about one.
    var gameID: String { id.hasPrefix(Self.trial) ? String(id.dropFirst(Self.trial.count)) : id }

    /// `early` in minutes. Missing the start, because the app was closed, still counts while the thing is on.
    func isDue(at now: Date, early: Int) -> Bool { now >= start.addingTimeInterval(Double(early) * -60) && now < end }

    func words(at now: Date) -> String {
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded())
        let when: String
        switch minutes {
        case 2...: when = "Starts in \(minutes) minutes"
        case 1: when = "Starts in a minute"
        case -2...0: when = "Starting now"
        case -59 ... -3: when = "Started \(-minutes) minutes ago"
        default: when = "Already playing"
        }
        return channel.map { "\(when) on \($0.title)" } ?? when
    }
}

/// The screen's refresh rate that shows a stream's pictures evenly.
enum ScreenRate {
    static func fitting(_ frames: Double) -> Float? {
        let known: [(frames: Double, screen: Float)] = [
            (23.976, 23.976), (24, 24), (25, 50), (29.97, 59.94), (30, 60), (50, 50), (59.94, 59.94), (60, 60),
            // Some broadcasts count every picture twice.
            (100, 50), (119.88, 59.94), (120, 60),
        ]
        guard let best = known.min(by: { abs($0.frames - frames) < abs($1.frames - frames) }),
              abs(best.frames - frames) < best.frames * 0.006 else { return nil }
        return best.screen
    }

    /// For streams that don't say: counted pictures are only good enough to tell 25 and 50 from 30 and 60.
    static func counted(_ frames: Double) -> Float? {
        for (rate, screen) in [(25.0, Float(50)), (50, 50), (29.97, 59.94), (59.94, 59.94)] where abs(frames - rate) < rate * 0.03 { return screen }
        return nil
    }
}
