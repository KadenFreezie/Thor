import Foundation

/// A score in the game on screen, and where it is in the recording.
struct BigPlay: Identifiable, Equatable {
    let id: Int
    /// Just before it happened, in seconds of recording.
    let at: Double
    /// "Bengals touchdown"
    let title: String
    /// "Bengals 14, Colts 10"
    fileprivate(set) var score: String
    fileprivate let home: Bool
    fileprivate var points: Int
}

/// Turns a game's changing score into the moments worth going back to.
struct BigPlays {
    private(set) var all: [BigPlay] = []
    private var game: String?
    private var points: (away: Int, home: Int)?
    /// Who was last ahead, in basketball. True is the home side.
    private var leader: Bool?
    private var count = 0

    /// A mark gives itself away, so it only shows once the viewer is well past it.
    static let wait = 45.0

    /// The feed learns of a score a little after it happens, and a play takes a while to build up.
    private static func lead(_ sport: String) -> Double { sport == "basketball" ? 20 : 35 }

    /// `now` is how far the recording is.
    mutating func take(_ next: Game, now: Double) {
        guard let away = next.away, let home = next.home, let a = away.score.flatMap({ Int($0) }), let h = home.score.flatMap({ Int($0) }) else {
            // Scores that went missing for a while: what changed meanwhile isn't something that just happened.
            if next.state == .live { points = nil }
            return
        }
        let sport = next.league.path.split(separator: "/").first.map(String.init) ?? ""
        defer { points = (a, h) }
        guard game == next.id, let before = points else {
            // Whatever the score is by now, it isn't something the viewer just saw.
            game = next.id
            leader = a == h ? nil : h > a
            return
        }
        let score = "\(away.team.short) \(a), \(home.team.short) \(h)"
        let at = max(0, now - Self.lead(sport))

        // Taken back after a review.
        if a < before.away { all.removeAll { !$0.home && $0.points > a } }
        if h < before.home { all.removeAll { $0.home && $0.points > h } }

        if sport == "basketball" {
            // Every basket would be too many. The lead changing hands is what matters.
            guard a != h else { return }
            let ahead = h > a
            defer { leader = ahead }
            guard let leader, leader != ahead, all.last.map({ at - $0.at > 45 }) ?? true else { return }
            add(at, "\((ahead ? home : away).team.short) take the lead", score, ahead, ahead ? h : a)
            return
        }
        for (side, gained, total) in [(away, a - before.away, a), (home, h - before.home, h)] where gained > 0 {
            let isHome = side == home
            let what: String
            switch (sport, gained) {
            case ("football", 1), ("football", 2):
                // The kick, or the two points, after a touchdown.
                if let last = all.lastIndex(where: { $0.home == isHome }), at - all[last].at < 300 {
                    all[last].score = score
                    all[last].points = total
                    continue
                }
                guard gained == 2 else { continue }
                what = "safety"
            case ("football", 3): what = "field goal"
            case ("football", 6...8): what = "touchdown"
            case ("baseball", 1): what = "run"
            case ("baseball", _): what = "\(gained) runs"
            case ("hockey", 1), ("soccer", 1), ("lacrosse", 1), ("field-hockey", 1), ("water-polo", 1): what = "goal"
            case ("rugby", 5): what = "try"
            case ("rugby-league", 4): what = "try"
            case ("volleyball", _): what = "set"
            default: what = "score"
            }
            add(at, "\(side.team.short) \(what)", score, isHome, total)
        }
    }

    private mutating func add(_ at: Double, _ title: String, _ score: String, _ home: Bool, _ points: Int) {
        count += 1
        all.append(BigPlay(id: count, at: at, title: title, score: score, home: home, points: points))
    }

    /// The ones that give nothing away to somebody who has watched up to here.
    func shown(watched: Double, oldest: Double) -> [BigPlay] { all.filter { $0.at >= oldest && $0.at + Self.wait <= watched } }
}
