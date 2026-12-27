import Foundation

/// Scores from somewhere else, for when ESPN's feed doesn't answer: the one behind theScore's app. It covers the big leagues,
/// but knows neither the networks nor ESPN's numbers for teams and games. So what comes from here is fitted onto what is
/// already known, and the teams someone follows and a game that is open on screen stay what they were.
enum BackupScores {
    /// Its names for the leagues it has.
    private static let names = [
        "football/nfl": "nfl", "football/college-football": "ncaaf", "football/cfl": "cfl", "basketball/nba": "nba", "basketball/wnba": "wnba",
        "basketball/mens-college-basketball": "ncaab", "hockey/nhl": "nhl", "baseball/mlb": "mlb", "soccer/usa.1": "mls",
        "soccer/eng.1": "epl", "soccer/uefa.champions": "chlg", "soccer/esp.1": "liga", "soccer/ita.1": "seri", "soccer/ger.1": "bund",
    ]

    static func covers(_ league: League) -> Bool { names[league.path] != nil }

    /// `day` is written "20261227", and means that day on the American east coast, as it does for ESPN.
    static func address(_ league: League, day: String) -> URL? {
        guard let name = names[league.path], day.count == 8, let year = Int(day.prefix(4)), let month = Int(day.dropFirst(4).prefix(2)), let date = Int(day.suffix(2)) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? calendar.timeZone
        guard let start = calendar.date(from: DateComponents(year: year, month: month, day: date)), let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        let clock = ISO8601DateFormatter()
        return URL(string: "https://api.thescore.com/\(name)/events?game_date.in=\(clock.string(from: start)),\(clock.string(from: end.addingTimeInterval(-1)))&rpp=-1")
    }

    /// `teams` and `games` are what is known of this league already.
    static func parse(_ data: Data, league: League, teams: [Team], games: [Game]) throws -> [Game] {
        let events: [Event]
        if let list = try? JSONDecoder().decode([String: LossyList<Event>].self, from: data)["events"] { events = list.items } else {
            // An error comes as an object without any.
            guard data.first(where: { $0 > 32 }) == UInt8(ascii: "[") else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No events")) }
            events = try JSONDecoder().decode(LossyList<Event>.self, from: data).items
        }
        let known = teams.map { (team: $0, words: words($0.name), short: words($0.short)) }
        // In these a nickname belongs to one team only. Elsewhere there are several Tigers and more than one United.
        let unique = ["football/nfl", "basketball/nba", "basketball/wnba", "hockey/nhl", "baseball/mlb"].contains(league.path)

        func team(_ from: Event.Club) -> Team {
            let name = words(from.name)
            if let hit = known.first(where: { $0.words == name }) { return hit.team }
            if unique, let hit = known.first(where: { !$0.short.isEmpty && name.suffix($0.short.count).elementsEqual($0.short) }) { return hit.team }
            return Team(league: league.path, teamID: "s\(from.id)", name: from.name, short: from.short ?? from.name, logo: from.logo)
        }

        return events.map { event in
            let away = team(event.away), home = team(event.home)
            let before = games.first { $0.away?.team.id == away.id && $0.home?.team.id == home.id && abs($0.start.timeIntervalSince(event.start)) < 12 * 3600 }
            func side(_ team: Team, _ score: String?, _ other: String?, _ old: Side?) -> Side {
                let won = event.state == .final && (score.flatMap { Int($0) } ?? 0) > (other.flatMap { Int($0) } ?? 0)
                return Side(team: old?.team ?? team, score: score ?? old?.score, record: old?.record, rank: old?.rank, winner: won, periods: [])
            }
            return Game(league: league, eventID: before?.eventID ?? "s\(event.id)", title: before?.title ?? "\(away.name) at \(home.name)",
                        start: event.start, state: event.state, status: event.status,
                        away: side(away, event.awayScore, event.homeScore, before?.away), home: side(home, event.homeScore, event.awayScore, before?.home),
                        networks: before?.networks ?? [], venue: before?.venue ?? event.venue, note: before?.note)
        }
    }

    /// Lowercase and without accents, dots and the letters clubs carry around.
    private static func words(_ name: String) -> [String] {
        name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "'", with: "").replacingOccurrences(of: ".", with: "").lowercased()
            .split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !["fc", "afc", "cf", "sc"].contains($0) }
    }

    private struct Event: Decodable {
        struct Club {
            let id: String
            let name: String
            let short: String?
            let logo: String?

            init?(_ c: KeyedDecodingContainer<AnyKey>?) {
                guard let c, let name = c.string("full_name", "name") else { return nil }
                self.name = name
                id = c.string("id") ?? name
                short = c.string("medium_name", "short_name", "name")
                logo = c.object("logos")?.string("large", "w72xh72", "small")
            }
        }

        let id: String
        let start: Date
        let state: Game.State
        let status: String
        let away: Club
        let home: Club
        let awayScore: String?
        let homeScore: String?
        let venue: String?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let id = c.string("id"), let start = BackupScores.date(c.string("game_date")),
                  let away = Club(c.object("away_team")), let home = Club(c.object("home_team")) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a game"))
            }
            self.id = id
            self.start = start
            self.away = away
            self.home = home
            let box = c.object("box_score"), score = box?.object("score"), label = box?.object("progress")?.string("clock_label") ?? ""
            awayScore = score?.object("away")?.string("score")
            homeScore = score?.object("home")?.string("score")
            venue = c.string("stadium")
            switch c.string("status")?.lowercased() ?? "" {
            case "pre_game", "": state = .upcoming; status = ""
            case "in_progress": state = .live; status = label
            case "half_over": state = .live; status = "Halftime"
            case "final": state = .final; status = label.isEmpty ? "Final" : label
            case let other:
                // "delayed", "postponed" and the like.
                state = other.contains("delay") && awayScore != nil ? .live : other.contains("delay") ? .upcoming : .final
                status = other.replacingOccurrences(of: "_", with: " ").capitalized
            }
        }
    }

    /// "Mon, 02 Nov 2026 02:00:00 -0000"
    static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        return clock.date(from: text) ?? Scoreboard.date(text)
    }

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return f
    }()
}
