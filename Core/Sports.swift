import Foundation

struct League: Identifiable, Hashable {
    enum Style { case teams, event }
    /// Where the feed keeps it, such as "football/nfl".
    let path: String
    let name: String
    var style = Style.teams
    /// Extra query, for leagues whose feed otherwise lists only the biggest games.
    var query = ""
    /// Words that mark a broadcast of this sport in a guide.
    var words: [String] = []
    /// Columns of its table, as (heading, stat name). Empty when it has no table.
    var columns: [Column] = []

    struct Column: Hashable { let heading: String; let stat: String }

    var id: String { path }

    private static func cols(_ pairs: [(String, String)]) -> [Column] { pairs.map { Column(heading: $0.0, stat: $0.1) } }
    private static let football = cols([("W", "wins"), ("L", "losses"), ("T", "ties"), ("PCT", "winpercent"), ("PF", "pointsfor"), ("PA", "pointsagainst"), ("STRK", "streak")])
    private static let court = cols([("W", "wins"), ("L", "losses"), ("PCT", "winpercent"), ("GB", "gamesbehind"), ("STRK", "streak")])
    private static let ice = cols([("GP", "gamesplayed"), ("W", "wins"), ("L", "losses"), ("OTL", "otlosses"), ("PTS", "points"), ("STRK", "streak")])
    private static let soccer = cols([("GP", "gamesplayed"), ("W", "wins"), ("D", "ties"), ("L", "losses"), ("GD", "pointdifferential"), ("PTS", "points")])

    static let all: [League] = [
        League(path: "football/nfl", name: "NFL", words: ["nfl"], columns: football),
        League(path: "basketball/nba", name: "NBA", words: ["nba"], columns: court),
        League(path: "hockey/nhl", name: "NHL", words: ["nhl"], columns: ice),
        League(path: "baseball/mlb", name: "MLB", words: ["mlb"], columns: court),
        League(path: "football/college-football", name: "College Football", query: "groups=80&limit=300", words: ["college football", "ncaaf"]),
        League(path: "basketball/mens-college-basketball", name: "Men's College Basketball", query: "groups=50&limit=400", words: ["college basketball", "ncaab"]),
        League(path: "basketball/womens-college-basketball", name: "Women's College Basketball", query: "groups=50&limit=400",
               words: ["women's college basketball", "women's basketball", "ncaaw"]),
        League(path: "baseball/college-softball", name: "College Softball", query: "limit=400", words: ["softball"]),
        League(path: "basketball/wnba", name: "WNBA", words: ["wnba"], columns: court),
        League(path: "soccer/usa.1", name: "MLS", words: ["mls"], columns: soccer),
        League(path: "soccer/eng.1", name: "Premier League", words: ["premier league", "epl"], columns: soccer),
        League(path: "soccer/uefa.champions", name: "Champions League", words: ["champions league"], columns: soccer),
        League(path: "soccer/uefa.europa", name: "Europa League", words: ["europa league"], columns: soccer),
        League(path: "soccer/esp.1", name: "La Liga", words: ["la liga", "laliga"], columns: soccer),
        League(path: "soccer/ita.1", name: "Serie A", words: ["serie a"], columns: soccer),
        League(path: "soccer/ger.1", name: "Bundesliga", words: ["bundesliga"], columns: soccer),
        League(path: "soccer/fra.1", name: "Ligue 1", words: ["ligue 1"], columns: soccer),
        League(path: "soccer/mex.1", name: "Liga MX", words: ["liga mx"], columns: soccer),
        League(path: "mma/ufc", name: "UFC", style: .event, words: ["ufc"]),
        League(path: "racing/f1", name: "Formula 1", style: .event, words: ["formula 1", "f1", "grand prix"]),
        League(path: "racing/nascar-premier", name: "NASCAR", style: .event, words: ["nascar"]),
        League(path: "golf/pga", name: "PGA Tour", style: .event, words: ["pga"]),
    ]

    static func at(_ path: String) -> League? { all.first { $0.path == path } }
}

struct Team: Codable, Hashable, Identifiable {
    let league: String
    let teamID: String
    /// "Cincinnati Bengals"
    let name: String
    /// "Bengals"
    let short: String
    /// Other ways a guide may write it: the city and the nickname.
    var others: [String] = []
    var logo: String?
    /// Six hex digits.
    var color: String?

    var id: String { "\(league)|\(teamID)" }

    init(league: String, teamID: String, name: String, short: String, others: [String] = [], logo: String? = nil, color: String? = nil) {
        self.league = league
        self.teamID = teamID
        self.name = name
        self.short = short
        self.others = others
        self.logo = logo
        self.color = color
    }

    init?(_ c: KeyedDecodingContainer<AnyKey>, league: String) {
        guard let id = c.string("id"), let name = c.string("displayName", "name") else { return nil }
        self.league = league
        teamID = id
        self.name = name
        short = c.string("shortDisplayName") ?? name
        others = [c.string("location"), c.string("name"), c.string("nickname")].compactMap { $0 }
        logo = c.string("logo") ?? ((try? c.decode(LossyList<Logo>.self, forKey: AnyKey("logos")))?.items.first?.href)
        color = c.string("color")
    }

    private struct Logo: Decodable { let href: String }
}

struct Side: Hashable {
    let team: Team
    let score: String?
    let record: String?
    let rank: Int?
    let winner: Bool
    /// Points per quarter, period, half or inning.
    let periods: [String]
}

struct Game: Identifiable, Hashable {
    enum State: String { case upcoming = "pre", live = "in", final = "post" }

    let league: League
    let eventID: String
    let title: String
    let start: Date
    let state: State
    /// "Q3 4:12", "Halftime", "Final/OT"
    let status: String
    let away: Side?
    let home: Side?
    let networks: [String]
    let venue: String?
    let note: String?

    var id: String { "\(league.path)|\(eventID)" }
    var sides: [Side] { [away, home].compactMap { $0 } }

    /// How long to look for it in the guide.
    var end: Date { start.addingTimeInterval(league.style == .event ? 4 * 3600 : 3 * 3600) }

    func involves(_ teams: Set<String>) -> Bool { sides.contains { teams.contains($0.team.id) } }

    /// On air first, then what's next, then results with the latest first.
    static func order(_ a: Game, _ b: Game) -> Bool {
        func rank(_ g: Game) -> Int { g.state == .live ? 0 : g.state == .upcoming ? 1 : 2 }
        if rank(a) != rank(b) { return rank(a) < rank(b) }
        if a.start != b.start { return a.state == .final ? a.start > b.start : a.start < b.start }
        return a.id < b.id
    }
}

struct Scoreboard {
    let games: [Game]

    static func parse(_ data: Data, league: League) throws -> Scoreboard {
        let decoder = JSONDecoder()
        decoder.userInfo[key] = league
        return Scoreboard(games: try decoder.decode(Root.self, from: data).games)
    }

    private static let key = CodingUserInfoKey(rawValue: "league")!

    private struct Root: Decodable {
        let games: [Game]
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard c.contains(AnyKey("events")) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No events"))
            }
            games = ((try? c.decode(LossyList<Event>.self, forKey: AnyKey("events")))?.items ?? []).flatMap(\.games)
        }
    }

    private struct Event: Decodable {
        let games: [Game]
        init(from decoder: Decoder) throws {
            guard let league = decoder.userInfo[Scoreboard.key] as? League else { games = []; return }
            let c = try decoder.container(keyedBy: AnyKey.self)
            let id = c.string("id") ?? UUID().uuidString
            let name = c.string("name", "shortName") ?? league.name
            let parts = (try? c.decode(LossyList<Contest>.self, forKey: AnyKey("competitions")))?.items ?? []
            if league.style == .teams {
                games = parts.prefix(1).compactMap { part in
                    guard let start = part.date ?? Scoreboard.date(c.string("date")) else { return nil }
                    let sides = part.sides.compactMap { $0.side(league.path) }
                    let home = part.sides.first { $0.home }?.side(league.path) ?? sides.last
                    let away = part.sides.first { !$0.home }?.side(league.path) ?? sides.first
                    guard sides.count >= 2 else { return nil }
                    return Game(league: league, eventID: id, title: name, start: start, state: part.state, status: part.detail,
                                away: away, home: home, networks: part.networks, venue: part.venue, note: part.note)
                }
            } else if parts.count > 1, parts.allSatisfy({ $0.kind != nil && $0.date != nil }), Set(parts.compactMap(\.date)).count > 1 {
                // A race weekend: each session is its own entry.
                games = parts.compactMap { part in
                    guard let start = part.date, let kind = part.kind else { return nil }
                    return Game(league: league, eventID: "\(id)-\(kind)", title: name, start: start, state: part.state, status: part.detail,
                                away: nil, home: nil, networks: part.networks, venue: part.venue, note: Scoreboard.session(kind))
                }
            } else {
                // A fight card or a tournament: one entry, running until its last part is over.
                guard let start = Scoreboard.date(c.string("date")) ?? parts.compactMap(\.date).min() else { games = []; return }
                let whole = c.object("status").map(Contest.status)
                let state: Game.State = parts.contains { $0.state == .live } ? .live
                    : parts.isEmpty ? whole?.state ?? .upcoming
                    : parts.allSatisfy { $0.state == .final } ? .final
                    : parts.contains { $0.state == .final } ? .live : .upcoming
                games = [Game(league: league, eventID: id, title: name, start: start, state: state,
                              status: parts.first { $0.state == .live }?.detail ?? whole?.detail ?? parts.last?.detail ?? "",
                              away: nil, home: nil, networks: parts.map(\.networks).first { !$0.isEmpty } ?? [],
                              venue: parts.compactMap(\.venue).first, note: nil)]
            }
        }
    }

    private struct Contest: Decodable {
        let date: Date?
        let kind: String?
        let state: Game.State
        let detail: String
        let sides: [Competitor]
        let networks: [String]
        let venue: String?
        let note: String?

        static func status(_ s: KeyedDecodingContainer<AnyKey>) -> (state: Game.State, detail: String) {
            let type = s.object("type")
            let state = type?.string("state").flatMap(Game.State.init) ?? .upcoming
            let detail = type?.string("shortDetail", "detail", "description") ?? ""
            // The feed's words can lag behind: a game that is on is no longer "Scheduled".
            return (state, state == .live && detail.lowercased().contains("scheduled") ? "" : detail)
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            date = Scoreboard.date(c.string("date", "startDate"))
            kind = c.object("type")?.string("abbreviation")
            (state, detail) = c.object("status").map(Self.status) ?? (.upcoming, "")
            sides = (try? c.decode(LossyList<Competitor>.self, forKey: AnyKey("competitors")))?.items ?? []
            let wide = ((try? c.decode(LossyList<Wide>.self, forKey: AnyKey("geoBroadcasts")))?.items ?? []).compactMap(\.name)
            let listed = ((try? c.decode(LossyList<Listed>.self, forKey: AnyKey("broadcasts")))?.items ?? []).flatMap(\.names)
            var seen = Set<String>()
            networks = (listed + wide).filter { seen.insert($0.lowercased()).inserted }
            let place = c.object("venue")
            let city = place?.object("address")?.string("city")
            venue = place?.string("fullName").map { name in city.map { "\(name), \($0)" } ?? name }
            note = (try? c.decode(LossyList<Headline>.self, forKey: AnyKey("notes")))?.items.first?.headline
        }
    }

    private struct Headline: Decodable { let headline: String }
    private struct Listed: Decodable { let names: [String] }
    private struct Wide: Decodable {
        let name: String?
        init(from decoder: Decoder) throws {
            name = try decoder.container(keyedBy: AnyKey.self).object("media")?.string("shortName")
        }
    }

    private struct Competitor: Decodable {
        let home: Bool
        private let make: (String) -> Side?
        func side(_ league: String) -> Side? { make(league) }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            home = c.string("homeAway") == "home"
            let score = c.string("score") ?? c.object("score")?.string("displayValue")
            let winner = (try? c.decode(Bool.self, forKey: AnyKey("winner"))) ?? false
            let record = (try? c.decode(LossyList<Record>.self, forKey: AnyKey("records")))?.items.first?.summary
            let rank = c.object("curatedRank")?.int("current").flatMap { (1...25).contains($0) ? $0 : nil }
            let periods = ((try? c.decode(LossyList<Period>.self, forKey: AnyKey("linescores")))?.items ?? []).map(\.text)
            let team = c.object("team")
            make = { league in
                guard let team, let parsed = Team(team, league: league) else { return nil }
                return Side(team: parsed, score: score, record: record, rank: rank, winner: winner, periods: periods)
            }
        }
    }

    private struct Record: Decodable { let summary: String }
    private struct Period: Decodable {
        let text: String
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            text = c.string("displayValue") ?? c.int("value").map(String.init) ?? "-"
        }
    }

    /// The feed writes "2026-12-26T21:30Z", without seconds, which Foundation's own parser rejects.
    static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        let full = text.count == 17 && text.hasSuffix("Z") ? text.dropLast() + ":00Z" : Substring(text)
        return clock.date(from: String(full))
    }

    /// Making one takes longer than using it, and a day of games has hundreds of dates.
    private static let clock = ISO8601DateFormatter()

    static func session(_ short: String) -> String {
        switch short.lowercased() {
        case "fp1": return "Practice 1"
        case "fp2": return "Practice 2"
        case "fp3": return "Practice 3"
        case "qual": return "Qualifying"
        case "ss", "sq": return "Sprint qualifying"
        case "sr", "sprint": return "Sprint"
        default: return short
        }
    }
}

struct Standings {
    struct Row: Identifiable, Hashable {
        let team: Team
        let values: [String]
        var id: String { team.id }
    }
    struct Group: Identifiable, Hashable {
        let name: String
        let rows: [Row]
        var id: String { name }
    }

    let groups: [Group]

    static func parse(_ data: Data, league: League) throws -> Standings {
        let decoder = JSONDecoder()
        decoder.userInfo[key] = league
        return Standings(groups: try decoder.decode(Node.self, from: data).groups)
    }

    private static let key = CodingUserInfoKey(rawValue: "league")!

    /// Conferences may hold divisions, which hold the table; soccer has a single level.
    private struct Node: Decodable {
        let groups: [Group]
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let league = decoder.userInfo[Standings.key] as? League else { groups = []; return }
            let below = ((try? c.decode(LossyList<Node>.self, forKey: AnyKey("children")))?.items ?? []).flatMap(\.groups)
            if !below.isEmpty { groups = below; return }
            let entries = (try? c.object("standings")?.decode(LossyList<Entry>.self, forKey: AnyKey("entries")))?.items ?? []
            let rows = entries.enumerated().sorted { ($0.element.place ?? $0.offset + 1, $0.offset) < ($1.element.place ?? $1.offset + 1, $1.offset) }
                .compactMap { _, entry -> Row? in
                    guard let team = entry.team(league.path) else { return nil }
                    return Row(team: team, values: league.columns.map { entry.stats[$0.stat] ?? "-" })
                }
            groups = rows.isEmpty ? [] : [Group(name: c.string("name") ?? league.name, rows: rows)]
        }
    }

    private struct Entry: Decodable {
        let stats: [String: String]
        let place: Int?
        private let make: (String) -> Team?
        func team(_ league: String) -> Team? { make(league) }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            var stats: [String: String] = [:]
            for stat in (try? c.decode(LossyList<Stat>.self, forKey: AnyKey("stats")))?.items ?? [] where stats[stat.name] == nil {
                stats[stat.name] = stat.value
            }
            self.stats = stats
            place = (stats["rank"] ?? stats["playoffseed"]).flatMap(Int.init)
            let team = c.object("team")
            make = { league in team.flatMap { Team($0, league: league) } }
        }
    }

    private struct Stat: Decodable {
        let name: String
        let value: String
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            name = (c.string("name", "type") ?? "").lowercased()
            value = c.string("displayValue") ?? c.string("value") ?? "-"
        }
    }
}

enum TeamList {
    static func parse(_ data: Data, league: String) throws -> [Team] {
        struct Wrapped: Decodable {
            let make: (String) -> Team?
            init(from decoder: Decoder) throws {
                let team = try decoder.container(keyedBy: AnyKey.self).object("team")
                make = { league in team.flatMap { Team($0, league: league) } }
            }
        }
        struct LeagueNode: Decodable { let teams: LossyList<Wrapped> }
        struct SportNode: Decodable { let leagues: LossyList<LeagueNode> }
        struct Root: Decodable { let sports: LossyList<SportNode> }
        return try JSONDecoder().decode(Root.self, from: data).sports.items
            .flatMap(\.leagues.items).flatMap(\.teams.items).compactMap { $0.make(league) }
            .sorted { $0.name < $1.name }
    }
}

// MARK: - Finding a game on the user's own channels

struct ChannelMatch: Identifiable, Hashable {
    enum Certainty: Int { case maybe, showing }
    let channel: Playable
    let certainty: Certainty
    var id: String { channel.id }
}

/// Finds which channels carry a game: first those whose guide or name says so, then those of the listed networks.
///
/// A playlist can hold tens of thousands of channels and a guide far more programmes, so all text is
/// prepared once, as plain lowercase bytes, and each game is then a quick byte search.
struct GameFinder {
    private struct Entry {
        let channel: Playable
        let words: [UInt8]
        /// The same without a leading "US:".
        let bare: [UInt8]
        let simple: String
    }

    private struct Listing {
        let start: TimeInterval
        let end: TimeInterval
        let from: Int
        let to: Int
        let owner: Int
    }

    private let entries: [Entry]
    private let owners: [[Int]]
    private let listings: [Listing]
    /// The text of every listing, end to end.
    private let text: [UInt8]

    init(channels: [Playable], guide: GuideFile?) {
        var entries: [Entry] = []
        var byGuideID: [String: [Int]] = [:]
        entries.reserveCapacity(channels.count)
        for channel in channels {
            let simple = GuideFile.simplify(channel.title)
            // Groups are often marked by lines such as "##### USA #####".
            guard !simple.isEmpty, !channel.title.hasPrefix("#") else { continue }
            if let guide {
                let own = channel.guideID?.lowercased()
                if let id = own.flatMap({ guide.channels[$0] == nil ? nil : $0 }) ?? guide.names[simple] {
                    byGuideID[id, default: []].append(entries.count)
                }
            }
            entries.append(Entry(channel: channel, words: Self.words(channel.title),
                                 bare: Self.words(GuideFile.withoutRegion(channel.title)), simple: simple))
        }

        var owners: [[Int]] = [], listings: [Listing] = [], text: [UInt8] = []
        for (id, holders) in byGuideID {
            for p in guide?.channels[id] ?? [] {
                let start = p.start.timeIntervalSince1970, end = p.end.timeIntervalSince1970
                // No game fits in half an hour.
                guard end - start > 2400 else { continue }
                let from = text.count
                Self.append(p.title, to: &text)
                if let summary = p.summary { Self.append(summary, to: &text) }
                listings.append(Listing(start: start, end: end, from: from, to: text.count, owner: owners.count))
            }
            owners.append(holders)
        }
        self.entries = entries
        self.owners = owners
        self.listings = listings
        self.text = text
    }

    /// The sharpest first, with `favourites` ahead among equals. `seen` is how many lines a channel's picture had.
    func channels(for game: Game, favourites: Set<String> = [], seen: [String: Int] = [:]) -> [ChannelMatch] {
        var found: [Int: ChannelMatch.Certainty] = [:]
        let wanted = Self.wanted(game)

        // Listed in the guide at game time.
        let start = game.start.timeIntervalSince1970
        text.withUnsafeBytes { all in
            for l in listings where l.start < start + 75 * 60 && l.end > start {
                if Self.mentions(UnsafeRawBufferPointer(rebasing: all[l.from..<l.to]), wanted) {
                    for i in owners[l.owner] { found[i] = .showing }
                }
            }
        }

        let networks = game.networks.flatMap(Self.aliases)
        let teams = game.sides.map { Self.words($0.team.name) }
        for (i, entry) in entries.enumerated() where found[i] == nil {
            let named = entry.words.withUnsafeBytes { bytes -> ChannelMatch.Certainty? in
                if Self.mentions(bytes, wanted) { return .showing }
                return teams.contains { Self.contains(bytes, $0) } ? .maybe : nil
            }
            if let named {
                found[i] = named
            } else if networks.contains(where: { entry.simple == $0.simple || $0.broadcast && Self.isLocal(entry.bare, of: $0.words) }) {
                found[i] = .maybe
            }
        }

        // The guide may know only one copy of a channel. If that one is showing the game, so are the others.
        let sure = found.filter { $0.value == .showing }.compactMap { ChannelFold.Mark(entries[$0.key].channel) }
        for (i, certainty) in found where certainty == .maybe {
            guard let mark = ChannelFold.Mark(entries[i].channel) else { continue }
            if sure.contains(where: { $0.name == mark.name && ($0.region == mark.region || $0.region == nil || mark.region == nil) }) { found[i] = .showing }
        }

        var ranks: [String: Int] = [:]
        for i in found.keys { let one = entries[i].channel; ranks[one.id] = ChannelFold.rank(one.title, lines: seen[one.id]) }
        return found.map { ChannelMatch(channel: entries[$0.key].channel, certainty: $0.value) }
            .sorted {
                if $0.certainty != $1.certainty { return $0.certainty.rawValue > $1.certainty.rawValue }
                let q = ranks[$0.id] ?? 0, r = ranks[$1.id] ?? 0
                if q != r { return q > r }
                let a = favourites.contains($0.id), b = favourites.contains($1.id)
                return a != b ? a : $0.channel.title < $1.channel.title
            }
            .prefix(24).map { $0 }
    }

    /// The game a channel is showing right now. Nil when that can't be told for sure.
    static func game(on channel: Playable, showing programme: Programme?, of games: [Game]) -> Game? {
        let live = games.filter { $0.state == .live && $0.sides.count == 2 }
        guard !live.isEmpty else { return nil }
        func names(_ text: String, _ wanted: [[[UInt8]]]) -> Bool { words(text).withUnsafeBytes { mentions($0, wanted) } }
        let text = [programme?.title, programme?.summary, channel.title].compactMap { $0 }.joined(separator: " ")
        let named = live.filter { names(text, wanted($0)) }
        if let first = named.first { return first }

        // Otherwise its network may have only one, as long as the guide doesn't say something else is on.
        let simple = GuideFile.simplify(channel.title), bare = words(GuideFile.withoutRegion(channel.title))
        let carried = live.filter { game in
            guard game.networks.flatMap(aliases).contains(where: { simple == $0.simple || $0.broadcast && isLocal(bare, of: $0.words) }) else { return false }
            guard let programme else { return true }
            let sport = game.league.path.split(separator: "/").first.map(String.init) ?? ""
            return names(programme.title, [(game.league.words + [sport]).map(words)])
        }
        return carried.count == 1 ? carried[0] : nil
    }

    /// "FOX 5 New York" is a FOX station; "FOX News" is another channel altogether.
    private static func isLocal(_ channel: [UInt8], of network: String) -> Bool {
        let head = Array(" \(network) ".utf8)
        guard channel.starts(with: head) else { return false }
        let next = String(decoding: channel.dropFirst(head.count).prefix { $0 != 32 }, as: UTF8.self)
        return !["news", "business", "sports", "sport", "soccer", "deportes", "weather", "nation", "cricket", "life", "kids", "movies"].contains(next)
    }

    /// What must be named: one phrase out of each group. For a match that means both teams, because one
    /// alone could be last week's game or a talk show.
    private static func wanted(_ game: Game) -> [[[UInt8]]] {
        if game.league.style == .event { return [[words(game.title)] + game.league.words.map(words)] }
        guard game.sides.count == 2 else { return [] }
        return game.sides.map { side in
            var seen = Set<[UInt8]>()
            // Three letters and the padding: enough for "PSG", too much for "A".
            return ([side.team.short, side.team.name] + side.team.others).map(words).filter { $0.count >= 5 && seen.insert($0).inserted }
        }
    }

    private static func mentions(_ bytes: UnsafeRawBufferPointer, _ wanted: [[[UInt8]]]) -> Bool {
        !wanted.isEmpty && wanted.allSatisfy { $0.contains { contains(bytes, $0) } }
    }

    private static func contains(_ bytes: UnsafeRawBufferPointer, _ phrase: [UInt8]) -> Bool {
        guard let base = bytes.baseAddress, bytes.count >= phrase.count else { return false }
        return phrase.withUnsafeBytes { memmem(base, bytes.count, $0.baseAddress!, $0.count) != nil }
    }

    /// Lowercase words, padded so whole words can be looked for: "UC Irvine (W)" becomes " uc irvine w ".
    static func words(_ text: String) -> [UInt8] {
        var out: [UInt8] = []
        append(text, to: &out)
        return out
    }

    private static func append(_ text: String, to out: inout [UInt8]) {
        out.append(32)
        let start = out.count
        var plain = true
        for byte in text.utf8 {
            switch byte {
            case 97...122, 48...57: out.append(byte)
            case 65...90: out.append(byte + 32)
            case 128...: plain = false
            default: if out[out.count - 1] != 32 { out.append(32) }
            }
            if !plain { break }
        }
        if !plain {
            // Accents and decorative letters need the slower road.
            out.removeSubrange(start...)
            for scalar in GuideFile.plain(text).unicodeScalars {
                if scalar.properties.isAlphabetic || scalar.properties.numericType != nil {
                    out.append(contentsOf: Array(String(scalar).utf8))
                } else if out[out.count - 1] != 32 {
                    out.append(32)
                }
            }
        }
        if out[out.count - 1] != 32 { out.append(32) }
    }

    /// The feed shortens network names. `broadcast` ones have local stations: "FOX 5 New York".
    private static func aliases(_ network: String) -> [(simple: String, words: String, broadcast: Bool)] {
        let known: [String: [String]] = [
            "nfl net": ["NFL Network"], "nba tv": ["NBA TV"], "usa net": ["USA Network", "USA"], "fs1": ["FS1", "Fox Sports 1"],
            "fs2": ["FS2", "Fox Sports 2"], "cbssn": ["CBS Sports Network"], "nhl net": ["NHL Network"], "mlbn": ["MLB Network"],
            "btn": ["Big Ten Network", "BTN"], "secn": ["SEC Network"], "accn": ["ACC Network"], "espnu": ["ESPNU"],
            "espn deportes": ["ESPN Deportes"], "golf": ["Golf Channel"], "trutv": ["truTV"], "prime video": ["Prime Video", "Amazon Prime Video"],
            "peacock": ["Peacock"], "tnt": ["TNT"], "sky sports": ["Sky Sports Main Event"],
        ]
        let locals: Set<String> = ["abc", "cbs", "nbc", "fox"]
        let key = network.lowercased()
        return (known[key] ?? [network]).map {
            (GuideFile.simplify($0), $0.lowercased(), locals.contains(key))
        }
    }
}

/// What the user follows, and whether results are kept off the screen.
struct SportsChoices: Codable, Equatable {
    var teams: [Team] = []
    var leagues: [String] = []
    var hideScores = false

    var teamIDs: Set<String> { Set(teams.map(\.id)) }
    var isEmpty: Bool { teams.isEmpty && leagues.isEmpty }

    func follows(_ team: Team) -> Bool { teams.contains { $0.id == team.id } }

    mutating func toggle(_ team: Team) {
        if follows(team) { teams.removeAll { $0.id == team.id } } else { teams.append(team) }
    }

    mutating func toggle(league: String) {
        if leagues.contains(league) { leagues.removeAll { $0 == league } } else { leagues.append(league) }
    }

    /// Every league whose games are needed for My Sports.
    var needed: [League] {
        let paths = Set(leagues + teams.map(\.league))
        return League.all.filter { paths.contains($0.path) }
    }
}
