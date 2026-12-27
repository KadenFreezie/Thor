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

    static let all: [League] = {
        guard ScoresFeed.isOn else { return usual + more }
        return (usual + more).filter { !ScoresFeed.missing.contains($0.path) }.map { league in
            // Only soccer has tables there.
            var league = league
            if !league.path.hasPrefix("soccer/") { league.columns = [] }
            return league
        }
    }()

    /// On from the start. The others wait to be switched on, under Sports > Leagues.
    static let usual: [League] = [
        League(path: "football/nfl", name: "NFL", words: ["nfl"], columns: football),
        League(path: "basketball/nba", name: "NBA", words: ["nba"], columns: court),
        League(path: "hockey/nhl", name: "NHL", words: ["nhl"], columns: ice),
        League(path: "baseball/mlb", name: "MLB", words: ["mlb"], columns: court),
        League(path: "football/college-football", name: "College Football", query: "groups=80&limit=300", words: ["college football", "ncaaf"]),
        League(path: "basketball/mens-college-basketball", name: "Men's College Basketball", query: "groups=50&limit=400", words: ["college basketball", "ncaab"]),
        League(path: "basketball/womens-college-basketball", name: "Women's College Basketball", query: "groups=50&limit=400",
               words: ["women's college basketball", "women's basketball", "ncaaw"]),
        League(path: "baseball/college-softball", name: "College Softball", query: "groups=31&limit=400", words: ["softball"]),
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

    private static func club(_ slug: String, _ name: String, _ words: [String], table: Bool = true) -> League {
        League(path: "soccer/\(slug)", name: name, words: words, columns: table ? soccer : [])
    }

    /// College sports without a group come back as a short list of the big games. More than 500 games asked for come back as 25.
    private static let more: [League] = [
        League(path: "football/ufl", name: "UFL", words: ["ufl"], columns: football),
        League(path: "football/cfl", name: "CFL", words: ["cfl"], columns: football),
        League(path: "basketball/nba-development", name: "NBA G League", words: ["g league"], columns: court),
        League(path: "basketball/nbl", name: "NBL Australia", words: ["nbl"], columns: court),
        League(path: "basketball/fiba", name: "FIBA Basketball World Cup", words: ["fiba"]),
        League(path: "baseball/college-baseball", name: "College Baseball", query: "groups=26&limit=400", words: ["college baseball"]),
        League(path: "baseball/world-baseball-classic", name: "World Baseball Classic", words: ["world baseball classic"]),
        League(path: "baseball/llb", name: "Little League World Series", words: ["little league"]),
        League(path: "baseball/caribbean-series", name: "Caribbean Series", words: ["caribbean series", "serie del caribe"]),
        League(path: "hockey/pwhl", name: "PWHL", words: ["pwhl"], columns: ice),
        League(path: "hockey/mens-college-hockey", name: "Men's College Hockey", query: "limit=400", words: ["college hockey"]),
        League(path: "hockey/womens-college-hockey", name: "Women's College Hockey", query: "limit=400", words: ["women's college hockey"]),

        club("usa.nwsl", "NWSL", ["nwsl"]),
        club("usa.ncaa.m.1", "Men's College Soccer", ["college soccer"], table: false),
        club("usa.ncaa.w.1", "Women's College Soccer", ["women's college soccer"], table: false),
        club("concacaf.leagues.cup", "Leagues Cup", ["leagues cup"], table: false),
        club("concacaf.champions", "CONCACAF Champions Cup", ["concacaf champions"], table: false),
        club("concacaf.gold", "Gold Cup", ["gold cup"], table: false),
        club("concacaf.nations.league", "CONCACAF Nations League", ["concacaf nations league"], table: false),
        club("fifa.world", "FIFA World Cup", ["fifa world cup", "world cup"]),
        club("fifa.wwc", "Women's World Cup", ["women's world cup"]),
        club("fifa.friendly", "International Friendlies", ["international friendly", "international soccer"], table: false),
        club("uefa.euro", "European Championship", ["uefa euro", "euro 2028"]),
        club("conmebol.america", "Copa América", ["copa america"]),
        club("uefa.europa.conf", "Conference League", ["conference league"]),
        club("uefa.wchampions", "Women's Champions League", ["women's champions league"]),
        club("eng.2", "EFL Championship", ["efl championship", "english championship", "efl"]),
        club("eng.3", "EFL League One", ["league one", "efl"]),
        club("eng.4", "EFL League Two", ["league two", "efl"]),
        club("eng.fa", "FA Cup", ["fa cup"], table: false),
        club("eng.league_cup", "Carabao Cup", ["carabao cup", "efl cup"], table: false),
        club("esp.copa_del_rey", "Copa del Rey", ["copa del rey"], table: false),
        club("ita.coppa_italia", "Coppa Italia", ["coppa italia"], table: false),
        club("ger.2", "2. Bundesliga", ["2 bundesliga"]),
        club("ger.dfb_pokal", "DFB-Pokal", ["dfb pokal", "german cup"], table: false),
        club("fra.coupe_de_france", "Coupe de France", ["coupe de france"], table: false),
        club("sco.1", "Scottish Premiership", ["scottish premiership", "spfl"]),
        club("ned.1", "Eredivisie", ["eredivisie"]),
        club("por.1", "Primeira Liga", ["primeira liga", "liga portugal"]),
        club("bel.1", "Belgian Pro League", ["belgian pro league"]),
        club("sui.1", "Swiss Super League", ["swiss super league"]),
        club("tur.1", "Süper Lig", ["super lig"]),
        club("gre.1", "Greek Super League", ["greek super league"]),
        club("ksa.1", "Saudi Pro League", ["saudi pro league"]),
        club("bra.1", "Brasileirão", ["brasileirao", "brazilian serie a"]),
        club("arg.1", "Liga Profesional Argentina", ["liga profesional", "argentine"]),
        club("col.1", "Colombian Primera A", ["primera a", "liga betplay"]),
        club("conmebol.libertadores", "Copa Libertadores", ["libertadores"]),
        club("conmebol.sudamericana", "Copa Sudamericana", ["sudamericana"]),
        club("jpn.1", "J1 League", ["j1 league", "j league"]),
        club("aus.1", "A-League", ["a league"]),

        League(path: "mma/pfl", name: "PFL", style: .event, words: ["pfl"]),
        League(path: "racing/irl", name: "IndyCar", style: .event, words: ["indycar"]),
        League(path: "racing/nascar-secondary", name: "NASCAR O'Reilly Series", style: .event, words: ["o'reilly", "xfinity"]),
        League(path: "racing/nascar-truck", name: "NASCAR Truck Series", style: .event, words: ["truck series"]),
        League(path: "golf/lpga", name: "LPGA Tour", style: .event, words: ["lpga"]),
        League(path: "golf/liv", name: "LIV Golf", style: .event, words: ["liv golf"]),
        League(path: "golf/eur", name: "DP World Tour", style: .event, words: ["dp world tour"]),
        League(path: "golf/champions-tour", name: "PGA Tour Champions", style: .event, words: ["pga tour champions", "champions tour"]),
        League(path: "golf/ntw", name: "Korn Ferry Tour", style: .event, words: ["korn ferry"]),
        League(path: "tennis/atp", name: "ATP Tennis", style: .event, words: ["atp", "tennis"]),
        League(path: "tennis/wta", name: "WTA Tennis", style: .event, words: ["wta", "tennis"]),

        League(path: "lacrosse/pll", name: "Premier Lacrosse League", words: ["pll", "lacrosse"]),
        League(path: "lacrosse/nll", name: "National Lacrosse League", words: ["nll", "lacrosse"]),
        League(path: "lacrosse/mens-college-lacrosse", name: "Men's College Lacrosse", query: "groups=90&limit=400", words: ["college lacrosse"]),
        League(path: "lacrosse/womens-college-lacrosse", name: "Women's College Lacrosse", query: "groups=90&limit=400", words: ["women's college lacrosse", "college lacrosse"]),
        League(path: "volleyball/womens-college-volleyball", name: "Women's College Volleyball", query: "groups=90&limit=400", words: ["women's college volleyball", "college volleyball"]),
        League(path: "volleyball/mens-college-volleyball", name: "Men's College Volleyball", query: "groups=90&limit=400", words: ["men's college volleyball"]),
        League(path: "rugby/164205", name: "Rugby World Cup", words: ["rugby world cup"]),
        League(path: "rugby/180659", name: "Six Nations", words: ["six nations"]),
        League(path: "rugby/244293", name: "The Rugby Championship", words: ["rugby championship"]),
        League(path: "rugby/289234", name: "Rugby Test Matches", words: ["rugby"]),
        League(path: "rugby/289262", name: "Major League Rugby", words: ["major league rugby"]),
        League(path: "rugby/242041", name: "Super Rugby Pacific", words: ["super rugby"]),
        League(path: "rugby/267979", name: "Premiership Rugby", words: ["premiership rugby", "gallagher"]),
        League(path: "rugby/270557", name: "United Rugby Championship", words: ["united rugby championship", "urc"]),
        League(path: "rugby/270559", name: "Top 14", words: ["top 14"]),
        League(path: "rugby/271937", name: "Rugby Champions Cup", words: ["rugby champions cup"]),
        League(path: "rugby-league/3", name: "NRL", words: ["nrl"]),
        League(path: "cricket/8048", name: "Indian Premier League", words: ["ipl", "indian premier league"]),
        League(path: "cricket/8044", name: "Big Bash League", words: ["big bash"]),
        League(path: "cricket/21266", name: "Major League Cricket", words: ["major league cricket"]),
        League(path: "cricket/21275", name: "SA20 Cricket", words: ["sa20"]),
        League(path: "cricket/8623", name: "Caribbean Premier League", words: ["caribbean premier league"]),
        League(path: "australian-football/afl", name: "AFL Australian Football", words: ["afl"]),
        League(path: "field-hockey/womens-college-field-hockey", name: "College Field Hockey", query: "limit=400", words: ["field hockey"]),
        League(path: "water-polo/mens-college-water-polo", name: "Men's College Water Polo", query: "limit=400", words: ["water polo"]),
        League(path: "water-polo/womens-college-water-polo", name: "Women's College Water Polo", query: "limit=400", words: ["women's water polo"]),
    ]

    private static let paths = Dictionary(all.map { ($0.path, $0) }) { a, _ in a }
    private static let usualPaths = Set(usual.map(\.path))

    static func at(_ path: String) -> League? { paths[path] }

    var isUsual: Bool { Self.usualPaths.contains(path) }

    /// Its table comes by conference, unless asked for by division.
    var hasDivisions: Bool { ["football/nfl", "basketball/nba", "hockey/nhl", "baseball/mlb"].contains(path) }

    /// A row of its table where there is room for one value: wins and losses, or the points where those decide.
    func brief(_ values: [String]) -> String {
        func value(_ heading: String) -> String? {
            guard let i = columns.firstIndex(where: { $0.heading == heading }), i < values.count, values[i] != "-" else { return nil }
            return values[i]
        }
        if path.hasPrefix("soccer/") { return value("PTS") ?? "-" }
        guard let won = value("W"), let lost = value("L") else { return "-" }
        // A tie is rare enough to leave out while there is none.
        let third = value("OTL") ?? value("T").flatMap { $0 == "0" ? nil : $0 }
        return ([won, lost] + (third.map { [$0] } ?? [])).joined(separator: "-")
    }

    var briefHeading: String { path.hasPrefix("soccer/") ? "PTS" : columns.contains { $0.heading == "OTL" } ? "W-L-OT" : "W-L" }

    /// Here a nickname belongs to one team only. Elsewhere there are several Tigers and more than one United.
    var hasOwnNicknames: Bool { ["football/nfl", "basketball/nba", "basketball/wnba", "hockey/nhl", "baseball/mlb"].contains(path) }

    private var sport: String {
        switch path.prefix(while: { $0 != "/" }) {
        case "football": return "Football"
        case "basketball": return "Basketball"
        case "baseball": return "Baseball and Softball"
        case "hockey": return "Hockey"
        case "soccer": return "Soccer"
        case "mma": return "Fighting"
        case "racing": return "Racing"
        case "golf": return "Golf"
        case "tennis": return "Tennis"
        case "lacrosse": return "Lacrosse"
        case "volleyball": return "Volleyball"
        case "rugby", "rugby-league": return "Rugby"
        case "cricket": return "Cricket"
        default: return "More Sports"
        }
    }

    /// All of them by sport, for picking.
    static let bySport: [(sport: String, leagues: [League])] = {
        var order: [String] = [], groups: [String: [League]] = [:]
        for league in all {
            if groups[league.sport] == nil { order.append(league.sport) }
            groups[league.sport, default: []].append(league)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }()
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
    /// "CIN", for its badge. Teams saved by an older version have none.
    var code: String?
    /// Six hex digits.
    var color: String?

    var id: String { "\(league)|\(teamID)" }

    init(league: String, teamID: String, name: String, short: String, others: [String] = [], code: String? = nil, color: String? = nil) {
        self.league = league
        self.teamID = teamID
        self.name = name
        self.short = short
        self.others = others
        self.code = code
        self.color = color
    }

    init?(_ c: KeyedDecodingContainer<AnyKey>, league: String) {
        guard let id = c.string("id"), let name = c.string("displayName", "name") else { return nil }
        self.league = league
        teamID = id
        self.name = name
        short = c.string("shortDisplayName") ?? name
        others = [c.string("location"), c.string("name"), c.string("nickname")].compactMap { $0 }
        code = c.string("abbreviation")
        color = c.string("color")?.replacingOccurrences(of: "#", with: "")
    }

    /// Its short name in large letters. There is room for "Norfolk State" instead of "Norfolk St".
    var headline: String {
        if name.hasPrefix(short + " ") || name.hasSuffix(" " + short) { return short }
        return others.filter { name.hasPrefix($0 + " ") }.max { $0.count < $1.count } ?? short
    }

    /// What its full name adds to that: "Volunteers" for Tennessee, "Cincinnati" for the Bengals.
    var rest: String? {
        let short = headline
        if name == short { return nil }
        if name.hasPrefix(short + " ") { return String(name.dropFirst(short.count + 1)) }
        if name.hasSuffix(" " + short) { return String(name.dropLast(short.count + 1)) }
        // "Norfolk St" is no part of "Norfolk State Spartans".
        return name
    }

    /// Short enough for anywhere.
    var letters: String {
        if let code, !code.isEmpty { return String(code.prefix(4)).uppercased() }
        let words = short.split { !$0.isLetter && !$0.isNumber }
        return (words.count > 1 ? String(words.prefix(3).compactMap(\.first)) : String(short.prefix(3))).uppercased()
    }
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
            let wide = (try? c.decode(LossyList<Wide>.self, forKey: AnyKey("geoBroadcasts")))?.items ?? []
            let listed = ((try? c.decode(LossyList<Listed>.self, forKey: AnyKey("broadcasts")))?.items ?? []).flatMap(\.names)
            var ranks: [String: Int] = [:]
            for one in wide { if let name = one.name?.lowercased() { ranks[name] = min(one.rank, ranks[name] ?? one.rank) } }
            var seen = Set<String>()
            // What a TV has first: the whole country's channels, then a team's own, and apps and season passes last.
            let names = (listed + wide.compactMap(\.name)).filter { seen.insert($0.lowercased()).inserted }
            var ordered: [(rank: Int, at: Int, name: String)] = []
            for (at, name) in names.enumerated() { ordered.append((ranks[name.lowercased()] ?? Wide.guess(name), at, name)) }
            networks = ordered.filter { $0.rank != Wide.radio }.sorted { ($0.rank, $0.at) < ($1.rank, $1.at) }.map(\.name)
            let place = c.object("venue")
            let city = place?.object("address")?.string("city")
            venue = place?.string("fullName").map { name in city.map { "\(name), \($0)" } ?? name }
            note = (try? c.decode(LossyList<Headline>.self, forKey: AnyKey("notes")))?.items.first?.headline
        }
    }

    private struct Headline: Decodable { let headline: String }
    private struct Listed: Decodable { let names: [String] }
    private struct Wide: Decodable {
        static let radio = 9
        let name: String?
        let rank: Int

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            name = c.object("media")?.string("shortName")
            switch c.object("type")?.string("shortName")?.lowercased() ?? "tv" {
            case "radio": rank = Self.radio
            case "tv": rank = ["home", "away"].contains(c.object("market")?.string("type")?.lowercased()) ? 1 : 0
            default: rank = 3
            }
        }

        /// For a name the feed says nothing more about.
        static func guess(_ name: String) -> Int { name.lowercased().hasSuffix("league pass") ? 3 : 2 }
    }

    private struct Competitor: Decodable {
        let home: Bool
        private let make: (String) -> Side?
        func side(_ league: String) -> Side? { make(league) }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            home = c.string("homeAway") == "home"
            // Cricket adds the overs: "161/5 (18/20 ov, target 156)".
            let score = (c.string("score") ?? c.object("score")?.string("displayValue"))?.components(separatedBy: " (").first
            let winner = (try? c.decode(Bool.self, forKey: AnyKey("winner"))) ?? (c.string("winner") == "true")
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
    /// "ESPN", when it is one of those the game is announced for.
    var network: String?
    var id: String { channel.id }
}

/// Where a game can be seen, in a few words for its card.
struct WhereToWatch: Equatable {
    let text: String
    /// Whether it is in the user's own list.
    let have: Bool

    /// `searched` once the user's channels have been looked through. `feed` is a service such as ESPN+ whose channels are in
    /// the list, without one of them naming this game yet.
    static func of(_ game: Game, matches: [ChannelMatch], searched: Bool, feed: String? = nil, now: Date = Date()) -> WhereToWatch? {
        let sure = matches.filter { $0.certainty == .showing }, announced = game.networks.first.map(GameFinder.fullName)
        if game.state != .final {
            if let network = sure.lazy.compactMap(\.network).first { return WhereToWatch(text: network, have: true) }
            let own = matches.lazy.compactMap(\.network).first, named = sure.first.map { GameFinder.short($0.channel.title) }
            // Days ahead the guide has nothing yet, so the network says more than a channel from abroad that names the game.
            let soon = game.start < now.addingTimeInterval(24 * 3600)
            if let best = soon ? named ?? own ?? feed : own ?? feed ?? named { return WhereToWatch(text: best, have: true) }
            if searched, let announced { return WhereToWatch(text: "\(announced) · not in your playlist", have: false) }
            if searched, game.state == .upcoming { return WhereToWatch(text: "No channel announced yet", have: false) }
        }
        return announced.map { WhereToWatch(text: $0, have: false) }
    }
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
        /// Without its country and quality, wherever in the name those are.
        let mark: ChannelFold.Mark?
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
    /// The services with channels for single games, such as "espn+", by their key.
    private let feeds: Set<String>

    init(channels: [Playable], guide: GuideFile?) {
        var entries: [Entry] = []
        var byGuideID: [String: [Int]] = [:]
        entries.reserveCapacity(channels.count)
        var feeds = Set<String>()
        for channel in channels {
            let simple = GuideFile.simplify(channel.title)
            // Groups are often marked by lines such as "##### USA #####".
            guard !simple.isEmpty, !channel.title.hasPrefix("#") else { continue }
            feeds.formUnion(Self.services(in: channel.title))
            if let guide {
                let own = channel.guideID?.lowercased()
                if let id = own.flatMap({ guide.channels[$0] == nil ? nil : $0 }) ?? guide.names[simple] {
                    byGuideID[id, default: []].append(entries.count)
                }
            }
            entries.append(Entry(channel: channel, words: Self.words(channel.title),
                                 bare: Self.words(GuideFile.withoutRegion(channel.title)), simple: simple, mark: ChannelFold.Mark(channel)))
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
        self.feeds = feeds
    }

    /// The network of a game that the user has as a service with a channel for each game. Which of those it will be on
    /// shows only once the provider puts the teams in its name, mostly on the day itself.
    func feed(for game: Game) -> String? {
        game.networks.map(Self.fullName).first { network in Self.services(of: network).contains { feeds.contains($0) } }
    }

    /// Everyone writes these differently: "SEC Network+", "SECN+ 012", "SEC Plus 3" and "US (SEC+ 04) | Kentucky at Florida" are one service.
    static func services(in title: String) -> Set<String> {
        let plain = GuideFile.plain(title)
        guard ["+", "plus", "extra", "accnx", "peacock", "prime", "flo", "espn3", "espn 3"].contains(where: { plain.contains($0) }) else { return [] }
        return Set(plain.split { "|:()[]".contains($0) }.map { key(String($0)) }.filter { !$0.isEmpty })
    }

    /// A name with its spelling evened out, and without a number at the end.
    private static func key(_ name: String) -> String {
        let short = ["network": "n", "net": "n", "network+": "n+", "net+": "n+", "plus": "+", "extra": "x", "extra+": "x", "amazon": "", "premium": "", "live": "", "event": "", "events": "", "ppv": ""]
        let noise: Set<String> = ["us", "usa", "hd", "fhd", "uhd", "sd", "4k", "hevc", "h265", "raw", "vip", "1080p", "720p", "60fps", "backup"]
        var text = GuideFile.plain(name).split { !$0.isLetter && !$0.isNumber && $0 != "+" }.map(String.init).filter { !noise.contains($0) }.map { short[$0] ?? $0 }.joined()
        while let last = text.last, last.isNumber { text.removeLast() }
        return text
    }

    /// What to look for when a game is on `network`. ESPN+ also carries the college networks' extra games.
    private static func services(of network: String) -> [String] {
        switch key(network) {
        case "secn+", "sec+": return ["secn+", "sec+", "secnx", "secx", "espn+"]
        case "accnx", "accx", "accn+", "acc+": return ["accnx", "accx", "accn+", "acc+", "espn+"]
        case "espn+", "espnunlmtd", "espnunlimited": return ["espn+"]
        case "b1g+", "bigten+", "btn+": return ["b1g+", "bigten+", "btn+", "big+"]
        case "peacock": return ["peacock", "peacocktv", "peacocksports"]
        case "paramount+": return ["paramount+"]
        case "primevideo", "prime": return ["primevideo", "prime", "primesports", "primevideosports"]
        case "flohoops", "flosports", "flofootball", "flocollege": return ["flohoops", "flosports", "flofootball", "flocollege", "flo"]
        default: return []
        }
    }

    /// The sharpest first, with `favourites` ahead among equals. `seen` is how many lines a channel's picture had.
    func channels(for game: Game, favourites: Set<String> = [], seen: [String: Int] = [:]) -> [ChannelMatch] {
        var found: [Int: ChannelMatch.Certainty] = [:]
        let wanted = Self.wanted(game)

        // Listed in the guide at game time.
        let start = game.start.timeIntervalSince1970
        text.withUnsafeBytes { all in
            for l in listings where l.start < start + 75 * 60 && l.end > start {
                if wanted.isIn(UnsafeRawBufferPointer(rebasing: all[l.from..<l.to])) {
                    for i in owners[l.owner] { found[i] = .showing }
                }
            }
        }

        let networks = game.networks.map { (name: Self.fullName($0), aliases: Self.aliases($0)) }
        func network(_ entry: Entry) -> String? {
            networks.first { $0.aliases.contains { Self.carries(entry.simple, entry.mark?.name, entry.bare, $0) } }?.name
        }
        let teams = game.sides.map { Self.words($0.team.name) }
        for (i, entry) in entries.enumerated() where found[i] == nil {
            let named = entry.words.withUnsafeBytes { bytes -> ChannelMatch.Certainty? in
                if wanted.isIn(bytes) { return .showing }
                return teams.contains { Self.contains(bytes, $0) } ? .maybe : nil
            }
            if let named {
                found[i] = named
            } else if network(entry) != nil {
                found[i] = .maybe
            }
        }

        // The guide may know only one copy of a channel. If that one is showing the game, so are the others.
        let sure = found.filter { $0.value == .showing }.compactMap { entries[$0.key].mark }
        for (i, certainty) in found where certainty == .maybe {
            guard let mark = entries[i].mark else { continue }
            if sure.contains(where: { $0.name == mark.name && ($0.region == mark.region || $0.region == nil || mark.region == nil) }) { found[i] = .showing }
        }

        var ranks: [String: Int] = [:]
        for i in found.keys { let one = entries[i].channel; ranks[one.id] = ChannelFold.rank(one.title, lines: seen[one.id]) }
        // Among those that may have it, first its own network, and that one's American channel before one from abroad.
        var close: [String: Int] = [:]
        let all = found.map { i, certainty -> ChannelMatch in
            let entry = entries[i], name = network(entry)
            if certainty == .maybe, name != nil { close[entry.channel.id] = ["us", nil].contains(entry.mark?.region) ? 2 : 1 }
            return ChannelMatch(channel: entry.channel, certainty: certainty, network: name)
        }
        return all
            .sorted {
                if $0.certainty != $1.certainty { return $0.certainty.rawValue > $1.certainty.rawValue }
                let near = close[$0.id] ?? 0, far = close[$1.id] ?? 0
                if near != far { return near > far }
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
        func names(_ text: String, _ wanted: Wanted) -> Bool { words(text).withUnsafeBytes { wanted.isIn($0) } }
        let text = [programme?.title, programme?.summary, channel.title].compactMap { $0 }.joined(separator: " ")
        let named = live.filter { names(text, wanted($0)) }
        if let first = named.first { return first }

        // Otherwise its network may have only one, as long as the guide doesn't say something else is on.
        let simple = GuideFile.simplify(channel.title), bare = words(GuideFile.withoutRegion(channel.title)), mark = ChannelFold.Mark(channel)?.name
        let carried = live.filter { game in
            guard game.networks.flatMap(aliases).contains(where: { carries(simple, mark, bare, $0) }) else { return false }
            guard let programme else { return true }
            let sport = game.league.path.split(separator: "/").first.map(String.init) ?? ""
            return names(programme.title, Wanted(groups: [(game.league.words + [sport]).map(words)]))
        }
        return carried.count == 1 ? carried[0] : nil
    }

    /// Whether a channel is this network, going by its name.
    private static func carries(_ simple: String, _ mark: String?, _ bare: [UInt8], _ network: Alias) -> Bool {
        if simple == network.simple || mark == network.simple || simple == network.simple + "us" { return true }
        if network.broadcast { return isLocal(bare, of: network.words) }
        // "Prime Video 02": a service without a channel of its own gets a few numbered ones.
        guard network.numbered, let mark, mark.hasPrefix(network.simple) else { return false }
        let rest = mark.dropFirst(network.simple.count)
        return rest.count <= 2 && rest.allSatisfy(\.isNumber)
    }

    /// "CA (TSN+ 045) | NCAA Men's Basketball: Vanderbilt vs Tennessee" is TSN+ 045, and "US: ESPN" is ESPN.
    static func short(_ title: String) -> String {
        guard let cut = title.firstIndex(where: { $0 == "|" || $0 == ":" }) else { return title }
        let front = title[..<cut].trimmingCharacters(in: .whitespaces)
        if front.hasSuffix(")"), let open = front.firstIndex(of: "("), front.distance(from: front.startIndex, to: open) <= 5 {
            let inside = front[front.index(after: open)...].dropLast().trimmingCharacters(in: .whitespaces)
            if !inside.isEmpty { return inside }
        }
        let rest = title[title.index(after: cut)...].trimmingCharacters(in: .whitespaces)
        return front.count <= 3 && front.allSatisfy(\.isLetter) && !rest.isEmpty ? rest : title
    }

    /// "FOX 5 New York" is a FOX station; "FOX News" is another channel altogether.
    private static func isLocal(_ channel: [UInt8], of network: String) -> Bool {
        let head = Array(" \(network) ".utf8)
        guard channel.starts(with: head) else { return false }
        let next = String(decoding: channel.dropFirst(head.count).prefix { $0 != 32 }, as: UTF8.self)
        return !["news", "business", "sports", "sport", "soccer", "deportes", "weather", "nation", "cricket", "life", "kids", "movies", "mystery", "plus", "golazo"].contains(next)
    }

    /// What must be named: one phrase out of each group. For a match that means both teams, because one
    /// alone could be last week's game or a talk show.
    private static func wanted(_ game: Game) -> Wanted {
        if game.league.style == .event { return Wanted(groups: [[words(game.title)] + game.league.words.map(words)]) }
        guard game.sides.count == 2 else { return Wanted(groups: []) }
        let groups = game.sides.map { side in
            var seen = Set<[UInt8]>()
            // Three letters and the padding: enough for "PSG", too much for "A".
            return ([side.team.short, side.team.name] + side.team.others).flatMap(spellings).map(words).filter { $0.count >= 5 && seen.insert($0).inserted }
        }
        guard game.league.hasOwnNicknames else { return Wanted(groups: groups) }
        // Boston can be in New York for basketball and for hockey on the same evening.
        let sport = game.league.path.split(separator: "/").first.map(String.init) ?? ""
        return Wanted(groups: groups, proof: (game.sides.flatMap { [$0.team.short, $0.team.name] } + game.league.words + [sport]).map(words))
    }

    /// Guides like to write "Man Utd".
    private static func spellings(_ name: String) -> [String] {
        var all = [name]
        for (long, short) in [("United", "Utd"), (" State", " St")] where name.contains(long) { all.append(name.replacingOccurrences(of: long, with: short)) }
        return all
    }

    private struct Wanted {
        /// One phrase out of each has to be there.
        let groups: [[[UInt8]]]
        /// And one of these, if there are any: the names of two cities alone don't say which game it is.
        var proof: [[UInt8]] = []

        func isIn(_ bytes: UnsafeRawBufferPointer) -> Bool {
            !groups.isEmpty && groups.allSatisfy { $0.contains { GameFinder.contains(bytes, $0) } }
                && (proof.isEmpty || proof.contains { GameFinder.contains(bytes, $0) })
        }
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

    /// The feed shortens network names. The first of each is the full one.
    private static let known: [String: [String]] = [
        "nfl net": ["NFL Network"], "nba tv": ["NBA TV"], "usa net": ["USA Network", "USA"], "fs1": ["FS1", "Fox Sports 1"],
        "fs2": ["FS2", "Fox Sports 2"], "cbssn": ["CBS Sports Network"], "nhl net": ["NHL Network"], "mlbn": ["MLB Network"],
        "btn": ["Big Ten Network", "BTN"], "secn": ["SEC Network"], "accn": ["ACC Network"], "espnu": ["ESPNU"],
        "espn deportes": ["ESPN Deportes"], "golf": ["Golf Channel"], "trutv": ["truTV"], "prime video": ["Prime Video", "Amazon Prime Video", "Amazon Prime", "Prime Video Sports", "Thursday Night Football"],
        "amazon prime video": ["Prime Video", "Amazon Prime Video", "Amazon Prime"], "amazon prime": ["Prime Video", "Amazon Prime Video", "Amazon Prime"],
        "peacock": ["Peacock", "Peacock TV", "Peacock Sports"], "espn+": ["ESPN+", "ESPN Plus"], "espn unlmtd": ["ESPN Unlimited"],
        "secn+": ["SEC Network+", "SEC Network Plus", "SECN+"], "sec network+": ["SEC Network+", "SEC Network Plus", "SECN+"], "accnx": ["ACC Network Extra", "ACCNX"],
        "b1g+": ["B1G+", "Big Ten Plus", "Big Ten+"], "paramount+": ["Paramount+", "Paramount Plus"], "apple tv+": ["Apple TV+", "Apple TV"],
        "nfl network": ["NFL Network", "NFL Net"], "big ten network": ["Big Ten Network", "BTN"], "sec network": ["SEC Network", "SECN"], "acc network": ["ACC Network", "ACCN"],
        "tnt": ["TNT"], "sky sports": ["Sky Sports Main Event"], "tele": ["Telemundo"], "nbcsn": ["NBCSN", "NBC Sports Network"],
        "ion": ["ION", "ION Television"], "cw": ["The CW", "CW"], "the cw": ["The CW", "CW"], "cw network": ["The CW", "CW"], "the cw network": ["The CW", "CW"],
        "chsn": ["Chicago Sports Network", "CHSN"], "mnmt": ["Monumental Sports Network", "MNMT"], "marquee sports net": ["Marquee Sports Network", "Marquee"],
        "spectrum sports net": ["Spectrum SportsNet"], "yes": ["YES Network", "YES"], "sny": ["SNY", "SportsNet New York"], "msg": ["MSG", "MSG Network"],
        "nesn": ["NESN", "New England Sports Network"], "schn": ["Space City Home Network", "SCHN"],
        "nbc sports ba": ["NBC Sports Bay Area"], "nbc sports ca": ["NBC Sports California"],
    ]

    /// "USA Net" is short for "USA Network".
    static func fullName(_ network: String) -> String { known[network.lowercased()]?.first ?? network }

    private struct Alias {
        let simple: String
        let words: String
        /// Has local stations: "FOX 5 New York".
        let broadcast: Bool
        let numbered: Bool
    }

    /// All that a network may be called.
    private static func aliases(_ network: String) -> [Alias] {
        let locals: Set<String> = ["abc", "cbs", "nbc", "fox", "cw", "the cw", "telemundo", "univision", "ion"]
        return (known[network.lowercased()] ?? [network]).map {
            Alias(simple: GuideFile.simplify($0), words: $0.lowercased(), broadcast: locals.contains($0.lowercased()), numbered: fullName(network) == "Prime Video")
        }
    }
}

/// What the user follows, and whether results are kept off the screen.
struct SportsChoices: Codable, Equatable {
    var teams: [Team] = []
    var leagues: [String] = []
    var hideScores = false
    /// Usual leagues that were switched off and others that were switched on. Kept apart, so one that joins the usual ones
    /// in a later version shows up by itself.
    private(set) var hidden: Set<String> = []
    private(set) var added: Set<String> = []

    init() {}

    init(from decoder: Decoder) throws {
        // What an older version saved lacks the newer parts, and must not cost anyone their teams.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        teams = (try? c.decode([Team].self, forKey: .teams)) ?? []
        leagues = (try? c.decode([String].self, forKey: .leagues)) ?? []
        hideScores = (try? c.decode(Bool.self, forKey: .hideScores)) ?? false
        hidden = (try? c.decode(Set<String>.self, forKey: .hidden)) ?? []
        added = (try? c.decode(Set<String>.self, forKey: .added)) ?? []
    }

    /// Whether a league is part of the Sports page. What someone follows shows in My Sports either way.
    func shows(_ league: League) -> Bool { league.isUsual ? !hidden.contains(league.path) : added.contains(league.path) }

    var shown: [League] { League.all.filter(shows) }

    mutating func show(_ on: Bool, _ list: [League]) {
        for league in list {
            if league.isUsual {
                if on { hidden.remove(league.path) } else { hidden.insert(league.path) }
            } else if on { added.insert(league.path) } else { added.remove(league.path) }
        }
    }

    mutating func showUsual() { hidden = []; added = [] }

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
