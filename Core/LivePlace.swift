import Foundation

/// Where somebody is in a live channel that is being kept.
struct LivePlace {
    /// Seconds of recording.
    private(set) var position = 0.0
    /// Watching along, rather than going back.
    var atLive = true
    /// The furthest that has been watched.
    private(set) var watched = 0.0
    /// Where live is, as far as this viewer can be.
    private(set) var edge = 0.0
    private(set) var oldest = 0.0
    /// How far the player always runs behind what has arrived.
    private var lag = 0.0
    private var clock: Double?

    /// Playing starts anew from here.
    mutating func start(at time: Double, live: Bool) {
        position = time
        atLive = live
        clock = nil
    }

    /// `now` is the player's own time, nil while it stands still. Steps are added up, because a broadcast's clock jumps now and then.
    mutating func follow(_ now: Double?, start: Double, end: Double) {
        if let now, now.isFinite, now > 0 {
            let step = now - (clock ?? 0)
            if step > 0, step < 3 { position += step }
            clock = now
        }
        if atLive { lag = max(0, end - position) }
        edge = max(0, end - lag)
        oldest = min(start, edge)
        watched = max(watched, position)
    }

    /// For a player that keeps track of all this by itself.
    mutating func put(_ position: Double, oldest: Double, edge: Double, atLive: Bool) {
        self.position = position
        self.edge = max(edge, position)
        self.oldest = min(oldest, position)
        self.atLive = atLive
        watched = max(watched, position)
    }
}
