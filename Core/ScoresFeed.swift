import Foundation

/// What Thor's own scores server hands out: schedules, scores, teams and tables, made from TheSportsDB. See server/.
///
/// Its address comes from the build and not from here. Without one, Thor reads the feeds it always did.
enum ScoresFeed {
    static let address: URL? = (Bundle.main.object(forInfoDictionaryKey: "ThorScores") as? String).flatMap(parse)
    static var isOn: Bool { address != nil }

    /// Only a name behind HTTPS. A bare number would tell everyone who has the app where the server stands.
    static func parse(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https", let host = url.host?.lowercased(),
              host.contains("."), !host.contains(":"), host.split(separator: ".").last?.contains(where: \.isLetter) == true,
              !["local", "lan", "home", "internal"].contains(where: { host.hasSuffix("." + $0) }) else { return nil }
        return url
    }

    /// Leagues that TheSportsDB doesn't have.
    static let missing: Set<String> = [
        "baseball/college-softball", "baseball/college-baseball", "baseball/llb", "hockey/womens-college-hockey", "soccer/usa.ncaa.m.1", "soccer/usa.ncaa.w.1",
        "lacrosse/mens-college-lacrosse", "lacrosse/womens-college-lacrosse", "volleyball/womens-college-volleyball", "volleyball/mens-college-volleyball",
        "field-hockey/womens-college-field-hockey", "water-polo/mens-college-water-polo", "water-polo/womens-college-water-polo",
    ]

    /// One day of every league.
    struct Day {
        let games: [String: [Game]]
        /// The server has lost its own source. The games are right, the scores may be hours old.
        let scoresDown: Bool
        /// A line for everyone, such as when it will be back.
        let notice: String?
    }

    static func day(_ data: Data) throws -> Day {
        let page = try JSONDecoder().decode(DayPage.self, from: data)
        var games: [String: [Game]] = [:]
        for (path, list) in page.leagues {
            guard let league = League.at(path) else { continue }
            games[path] = list.items.map { $0.game(league) }
        }
        return Day(games: games, scoresDown: page.scores != "ok", notice: page.notice.flatMap { $0.isEmpty ? nil : $0 })
    }

    /// A team, and the number it had in the feed before this one.
    struct Known {
        let team: Team
        let was: String?
    }

    static func teams(_ data: Data, league: String) throws -> [Known] {
        try JSONDecoder().decode(TeamsPage.self, from: data).teams.items.map { Known(team: $0.team(league), was: $0.was) }
    }

    static func table(_ data: Data, league: League) throws -> Standings {
        Standings(groups: try JSONDecoder().decode(TablePage.self, from: data).groups.map { group in
            Standings.Group(name: group.name, rows: group.rows.items.map { row in
                Standings.Row(team: row.team.team(league.path), values: league.columns.map { (row.stats[$0.stat] ?? nil) ?? "-" })
            })
        })
    }

    // MARK: As it is sent

    private struct DayPage: Decodable {
        let scores: String
        let notice: String?
        let leagues: [String: LossyList<Event>]
    }
    private struct TeamsPage: Decodable { let teams: LossyList<Club> }
    private struct TablePage: Decodable {
        struct Group: Decodable { let name: String; let rows: LossyList<Row> }
        struct Row: Decodable { let team: Club; let stats: [String: String?] }
        let groups: [Group]
    }

    private struct Club: Decodable {
        let id: String
        let name: String
        let short: String?
        let code: String?
        let color: String?
        let others: [String]?
        let was: String?
        let score: String?
        let win: Bool?
        let line: [String]?
        /// "11-3"
        let rec: String?

        func team(_ league: String) -> Team {
            Team(league: league, teamID: id, name: name, short: short ?? name, others: others ?? [], code: code, color: color)
        }
        func side(_ league: String) -> Side {
            Side(team: team(league), score: score, record: rec, rank: nil, winner: win ?? false, periods: line ?? [])
        }
    }

    private struct Event: Decodable {
        let id: String
        let name: String
        let start: Double
        /// "2026-10-04", for a tournament that has a day but no time.
        let on: String?
        let state: String
        let status: String?
        let away: Club?
        let home: Club?
        let tv: [String]?
        let venue: String?

        func game(_ league: League) -> Game {
            var begins = Date(timeIntervalSince1970: start)
            if let parts = on?.split(separator: "-").compactMap({ Int($0) }), parts.count == 3,
               let day = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) { begins = day }
            return Game(league: league, eventID: id, title: away.flatMap { a in home.map { "\(a.name) at \($0.name)" } } ?? name, start: begins,
                        state: Game.State(rawValue: state) ?? .upcoming, status: status ?? "", away: away?.side(league.path), home: home?.side(league.path),
                        networks: tv ?? [], venue: venue, note: nil)
        }
    }
}

extension Game {
    /// The same game without a score that may be long out of date. What is over stays as it ended, and what has begun since then is on.
    func withoutScore(at now: Date) -> Game {
        guard state == .live || state == .upcoming && start <= now else { return self }
        func bare(_ side: Side?) -> Side? { side.map { Side(team: $0.team, score: nil, record: $0.record, rank: $0.rank, winner: false, periods: []) } }
        return Game(league: league, eventID: eventID, title: title, start: start, state: now < end ? .live : .final, status: "",
                    away: bare(away), home: bare(home), networks: networks, venue: venue, note: note)
    }
}

extension SportsChoices {
    /// Teams followed by the numbers of an earlier feed. They are looked up once under their new ones.
    var outdated: Set<String> { Set(teams.filter { !$0.teamID.hasPrefix("t") }.map(\.league)) }

    /// Swaps them for the same teams here. One that isn't found stays as it is.
    mutating func adopt(_ known: [ScoresFeed.Known]) {
        func plain(_ name: String) -> String { name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")) }
        var seen = Set<String>()
        teams = teams.map { old in
            guard !old.teamID.hasPrefix("t") else { return old }
            let same = known.filter { $0.team.league == old.league }
            return (same.first { plain($0.team.name) == plain(old.name) } ?? same.first { $0.was == old.teamID })?.team ?? old
        }.filter { seen.insert($0.id).inserted }
    }
}
