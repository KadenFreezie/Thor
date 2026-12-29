import Foundation

/// Made-up games for the demo playlist, so that Sports has something to show. The app says so wherever they are.
///
/// Every league plays all the time: a game starts at each even hour (UTC) and lasts two. demo/make.py writes the same games into the
/// demo's guide, so its channels really do list them. A test compares the two.
enum SampleGames {
    static let about = "Sample games. The teams and scores are made up. Real ones show once you add your own playlist."
    static let note = "A sample game with made-up teams and scores. The channel plays a free film in its place."
    static let length: TimeInterval = 7200

    static let clubs = [("Harbor City", "Gulls", "1f6fb2"), ("Ridgeline", "Yaks", "7a2f8f"), ("Copper Bay", "Miners", "b4551d"), ("Northfield", "Owls", "22714a"),
                        ("Red Mesa", "Herons", "a8232f"), ("Lakeshore", "Pilots", "1b3f73"), ("Stonebridge", "Stags", "5a6470"), ("Palm Point", "Comets", "0f7f86")]

    struct Series {
        let path: String
        let name: String
        /// The channel in the demo playlist.
        let network: String
        /// Who meets first. Every game after that moves both on by two, so nobody plays twice at once.
        let pair: (Int, Int)
        let periods: Int
        let minutes: Int
    }

    static let series = [Series(path: "football/nfl", name: "NFL", network: "Summit Sports", pair: (0, 1), periods: 4, minutes: 15),
                         Series(path: "basketball/nba", name: "NBA", network: "Arena One", pair: (3, 4), periods: 4, minutes: 12),
                         Series(path: "hockey/nhl", name: "NHL", network: "Rink TV", pair: (6, 7), periods: 3, minutes: 20),
                         Series(path: "soccer/eng.1", name: "Premier League", network: "Pitch TV", pair: (2, 5), periods: 2, minutes: 45)]

    /// Everything there is, and two teams.
    static var choices: SportsChoices {
        var choices = SportsChoices()
        for club in [0, 3] { choices.toggle(team(club, series[0].path)) }
        for one in series { choices.toggle(league: one.path) }
        return choices
    }

    static func team(_ i: Int, _ league: String) -> Team {
        let c = clubs[i % clubs.count]
        return Team(league: league, teamID: "t\(i % clubs.count)", name: "\(c.0) \(c.1)", short: c.1, others: [c.0, c.1], code: code(i), color: c.2)
    }

    /// The number of the game that is on.
    static func number(at now: Date) -> Int { Int((now.timeIntervalSince1970 / length).rounded(.down)) }

    static func teams(_ one: Series, _ number: Int) -> (away: Int, home: Int) {
        let on = 2 * (number % (clubs.count / 2))
        return ((one.pair.0 + on) % clubs.count, (one.pair.1 + on) % clubs.count)
    }

    // MARK: What Thor's scores server would say, see ScoresFeed

    static func reply(_ path: String, now: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> Data {
        let parts = path.split(separator: "/").map(String.init)
        let league = parts.dropFirst(2).joined(separator: "/").replacingOccurrences(of: ".json", with: "")
        let page: [String: Any]
        switch parts.count > 1 ? parts[1] : "" {
        case "tables.json": page = ["tables": series.map(\.path)]
        case "teams": page = ["teams": clubs.indices.map { node($0) }]
        case "table": page = ["groups": table(league)]
        default:
            page = ["v": 1, "scores": "ok", "leagues": Dictionary(uniqueKeysWithValues: series.indices.map { (series[$0].path, day(league, $0, now, calendar)) })]
        }
        return (try? JSONSerialization.data(withJSONObject: page)) ?? Data()
    }

    private static func day(_ stamp: String, _ league: Int, _ now: Date, _ calendar: Calendar) -> [[String: Any]] {
        let current = number(at: now)
        // The one before, the one that is on and the next two. Other days have two each: all twelve would be a crowd.
        let near = Set(current - 1...current + 2), evenings = Set((-1...7).flatMap { day in [0, 1].map { (current / 12 + day) * 12 + $0 } })
        return near.union(evenings).sorted().compactMap { number in
            let start = Date(timeIntervalSince1970: Double(number) * length), date = calendar.dateComponents([.year, .month, .day], from: start)
            guard String(format: "%04d%02d%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0) == stamp else { return nil }
            return game(league, number, now)
        }
    }

    private static func game(_ league: Int, _ number: Int, _ now: Date) -> [String: Any] {
        let one = series[league], pair = teams(one, number), start = Double(number) * length
        let played = (now.timeIntervalSince1970 - start) / length
        let state = played < 0 ? "pre" : played < 1 ? "in" : "post"
        var away = node(pair.away, one.path), home = node(pair.home, one.path)
        if state != "pre" {
            let lines = score(league, number, min(played, 1)), a = lines.away.reduce(0, +), h = lines.home.reduce(0, +)
            away["score"] = "\(a)"
            home["score"] = "\(h)"
            away["line"] = lines.away.map(String.init)
            home["line"] = lines.home.map(String.init)
            away["win"] = state == "post" && a > h
            home["win"] = state == "post" && h > a
        }
        return ["id": "sample\(number)", "name": "Sample game", "start": start, "state": state, "status": state == "in" ? clock(one, played) : state == "post" ? "Final" : "",
                "away": away, "home": home, "tv": [one.network], "venue": "\(clubs[pair.home].0) Arena", "note": note]
    }

    private static func clock(_ one: Series, _ played: Double) -> String {
        if one.path.hasPrefix("soccer") { return "\(1 + Int(played * 90))'" }
        let period = min(Int(played * Double(one.periods)), one.periods - 1)
        let left = max(1, Int((1 - (played * Double(one.periods) - Double(period))) * Double(one.minutes * 60)))
        return "\(one.path.hasPrefix("hockey") ? "P" : "Q")\(period + 1) \(left / 60):" + String(format: "%02d", left % 60)
    }

    /// Points by period, as far as the game has come. The same game always goes the same way.
    static func score(_ league: Int, _ number: Int, _ played: Double) -> (away: [Int], home: [Int]) {
        let one = series[league]
        var dice = Dice(state: UInt64(number * 4 + league))
        var events: [(at: Double, home: Bool, points: Int)] = []
        switch league {
        case 0:
            for i in 0..<8 { events.append(((Double(i) + dice.part()) / 8, dice.roll(2) == 1, [7, 3, 7, 7, 3][dice.roll(5)])) }
        case 1:
            for quarter in 0..<4 {
                for home in [false, true] {
                    let points = 22 + dice.roll(11), baskets = points / 2
                    for i in 0..<baskets { events.append(((Double(quarter) + (Double(i) + 0.5) / Double(baskets)) / 4, home, i == 0 ? 2 + points % 2 : 2)) }
                }
            }
        default:
            let chances = league == 2 ? 7 : 5
            for i in 0..<chances {
                let at = (Double(i) + dice.part()) / Double(chances), home = dice.roll(2) == 1
                if dice.roll(3) > 0 { events.append((at, home, 1)) }
            }
        }
        // Only soccer ends in a draw.
        let ahead = events.reduce(0) { $0 + ($1.home ? $1.points : -$1.points) }
        if ahead == 0, league != 3 { events.append((0.985, true, [3, 2, 1][league])) }

        let periods = min(Int(played * Double(one.periods)) + 1, one.periods)
        var away = Array(repeating: 0, count: periods), home = away
        for event in events where event.at <= played {
            let period = min(Int(event.at * Double(one.periods)), periods - 1)
            if event.home { home[period] += event.points } else { away[period] += event.points }
        }
        return (away, home)
    }

    private struct Dice {
        var state: UInt64
        mutating func roll(_ sides: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(sides))
        }
        mutating func part() -> Double { Double(roll(1000)) / 1000 }
    }

    // MARK: Teams and tables

    private static func code(_ i: Int) -> String { String(clubs[i % clubs.count].0.replacingOccurrences(of: " ", with: "").prefix(3)).uppercased() }

    /// With a league, the team's record there.
    private static func node(_ i: Int, _ league: String? = nil) -> [String: Any] {
        let c = clubs[i]
        var one: [String: Any] = ["id": "t\(i)", "name": "\(c.0) \(c.1)", "short": c.1, "others": [c.0, c.1], "code": code(i), "color": c.2]
        if let league, !league.hasPrefix("soccer") { one["rec"] = "\(12 - i % 4 * 2)-\(3 + i % 4 * 2)" }
        return one
    }

    private static func table(_ league: String) -> [[String: Any]] {
        if league.hasPrefix("soccer") {
            return [["name": "Table", "rows": clubs.indices.map { i -> [String: Any] in
                ["team": node(i), "stats": ["gamesplayed": "15", "wins": "\(11 - i)", "ties": "3", "losses": "\(1 + i)", "pointdifferential": i < 5 ? "+\(21 - i * 5)" : "\(21 - i * 5)", "points": "\(36 - i * 3)"]]
            }]]
        }
        return ["East", "West"].enumerated().map { group in
            ["name": group.element, "rows": (0..<4).map { i -> [String: Any] in
                let won = 12 - i * 2, lost = 3 + i * 2
                return ["team": node(group.offset * 4 + i), "stats": [
                    "wins": "\(won)", "losses": "\(lost)", "ties": "0", "otlosses": "0", "winpercent": "." + String(format: "%03d", won * 1000 / 15), "gamesbehind": i == 0 ? "-" : "\(i * 2)",
                    "pointsfor": "\(410 - i * 31)", "pointsagainst": "\(290 + i * 22)", "streak": i % 2 == 0 ? "W3" : "L1", "gamesplayed": "15", "points": "\(won * 2)",
                ]]
            }]
        }
    }
}
