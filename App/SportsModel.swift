import SwiftUI

/// Schedules, scores and tables, and what the user follows. They come from Thor's own server: see ScoresFeed.
@MainActor @Observable
final class SportsModel {
    private(set) var choices: SportsChoices { didSet { forget() } }
    private(set) var boards: [String: [Game]] = [:] { didSet { forget() } }
    private(set) var loading = false
    /// Set when nothing at all could be loaded.
    private(set) var unreachable = false
    /// The server is gone, or has no scores itself. Games and channels go on without them.
    private(set) var scoresDown = false
    /// What the server has to say to everyone.
    private var notice: String?
    /// Nobody wants to see them, so nobody asks for them either. Games, times and channels still come, once an hour.
    var hidesScores: Bool { choices.hideScores }
    /// One line for the pages with scores, while something is the matter.
    var news: String? { samples ? SampleGames.about : notice ?? (scoresDown && !hidesScores && !unreachable ? "Live scores are down right now. Games and channels still work." : nil) }

    /// The demo playlist is in use, so the games are made up. Nothing is asked for or kept then.
    private(set) var samples = false

    /// The leagues the server has a table for, once it has said so.
    private(set) var withTable: Set<String>?

    /// The day's answers that failed in a row.
    @ObservationIgnored private var misses = 0
    /// Followed teams were last looked up under their new numbers.
    @ObservationIgnored private var adopted = Date.distantPast
    @ObservationIgnored private var fetched: [String: Date] = [:]
    /// Being asked for right now.
    @ObservationIgnored private var underway: Set<String> = []
    /// Lists worked out from the boards. Pages ask for them on every redraw, and they only change with the boards, the choices and the day.
    @ObservationIgnored private var mineCache: (day: String, games: [Game])?
    @ObservationIgnored private var dayCache: [String: [(league: League, games: [Game])]] = [:]
    /// What failed, and when, so it isn't asked for again at once.
    @ObservationIgnored private var missed: [String: Date] = [:]
    @ObservationIgnored private var tables: [String: (fetched: Date, table: Standings)] = [:]
    @ObservationIgnored private var teamLists: [String: [Team]] = [:]

    @ObservationIgnored private var profile = Household.first

    init() { choices = Demo.isOn ? Demo.sports : SportsChoices() }

    static func key(_ profile: String) -> String { "sports" + (profile == Household.first ? "" : "|\(profile)") }

    /// Every profile follows its own teams.
    func use(profile id: String, samples made: Bool) {
        guard !Demo.isOn else { return }
        profile = id
        let changed = made != samples
        if changed {
            // Made-up games and real ones never meet.
            samples = made
            fetched = [:]; missed = [:]; tables = [:]; teamLists = [:]; withTable = nil
            misses = 0; scoresDown = false; unreachable = false; notice = nil
            boards = [:]
            if made { choices = SampleGames.choices }
        }
        if made { return }
        choices = UserDefaults.standard.data(forKey: Self.key(id)).flatMap { try? JSONDecoder().decode(SportsChoices.self, from: $0) } ?? SportsChoices()
    }

    func edit(_ change: (inout SportsChoices) -> Void) {
        let hid = hidesScores
        change(&choices)
        if hidesScores, !hid { dropScores() }
        // The scores that weren't asked for meanwhile are wanted right away.
        if hid, !hidesScores { fetched = [:]; missed = [:] }
        guard !Demo.isOn, !samples, let data = try? JSONEncoder().encode(choices) else { return }
        UserDefaults.standard.set(data, forKey: Self.key(profile))
        Sync.touched = Date()
    }

    // MARK: Reading

    private func forget() { mineCache = nil; dayCache = [:] }

    /// Games of one day by league: followed leagues first, then those with something on, then the rest.
    func day(_ day: Date) -> [(league: League, games: [Game])] {
        // Read first in any case: that is how a page learns that it has to redraw.
        let followed = Set(choices.needed.map(\.path)), boards = self.boards
        let stamp = Self.stamp(day)
        if let hit = dayCache[stamp] { return hit }
        let list = choices.shown.enumerated()
            .compactMap { offset, league -> (Int, League, [Game])? in
                let games = (boards["\(league.path)|\(stamp)"] ?? [])
                    // Race weekends arrive whole; show only this day's sessions.
                    .filter { !league.path.hasPrefix("racing") || Calendar.current.isDate($0.start, inSameDayAs: day) }
                    .sorted(by: Game.order)
                guard !games.isEmpty else { return nil }
                let rank = followed.contains(league.path) ? 0 : games.contains { $0.state == .live } ? 1 : 2
                return (rank * 100 + offset, league, games)
            }
            .sorted { $0.0 < $1.0 }
            .map { (league: $0.1, games: $0.2) }
        dayCache[stamp] = list
        return list
    }

    /// Everything followed, from yesterday to six days ahead.
    var mine: [Game] {
        let teams = choices.teamIDs, leagues = Set(choices.leagues), boards = self.boards, today = Self.stamp(Date())
        if let hit = mineCache, hit.day == today { return hit.games }
        let days = Self.week.map(Self.stamp)
        // A race weekend is listed on each of its days.
        var seen = Set<String>()
        let list = choices.needed.flatMap { league in days.flatMap { boards["\(league.path)|\($0)"] ?? [] } }
            .filter { (leagues.contains($0.league.path) || $0.involves(teams)) && seen.insert($0.id).inserted }
            .sorted { a, b in
                // While several games are on, your teams come before the rest of a league.
                if a.state == .live, b.state == .live, a.involves(teams) != b.involves(teams) { return a.involves(teams) }
                return Game.order(a, b)
            }
        mineCache = (today, list)
        return list
    }

    /// For Home: what you follow that is on or still to come, or today's games while nothing is followed.
    var ahead: [Game] {
        guard choices.isEmpty else { return mine.filter { $0.state != .final } }
        let today = day(Date()).flatMap(\.games)
        return today.filter { $0.state == .live } + today.filter { $0.state == .upcoming }
    }

    func loadAhead() async {
        if choices.isEmpty { await load(day: Date()) } else { await loadMine() }
    }

    func game(_ id: String) -> Game? { boards.values.lazy.flatMap { $0 }.first { $0.id == id }.map(latest) }

    /// The freshest copy of a game, for a page that stays open while it's played.
    func latest(_ game: Game) -> Game {
        var best = game
        var newest = Date.distantPast
        for (key, games) in boards where key.hasPrefix(game.league.path + "|") {
            let time = fetched[key] ?? .distantPast
            if time > newest, let copy = games.first(where: { $0.id == game.id }) {
                best = copy
                newest = time
            }
        }
        return best
    }

    // MARK: Loading

    /// The leagues that are switched on, and `also` one that a page or a reminder is about.
    func load(day: Date, also: League? = nil) async {
        let stamp = Self.stamp(day), shown = choices.shown
        let list = shown + [also].compactMap { $0 }.filter { !shown.contains($0) }
        await load(list.map { "\($0.path)|\(stamp)" })
    }

    /// One game as it is this moment.
    func fresh(_ game: Game) async -> Game? {
        // A day there is a day on the American east coast.
        let day = samples ? Self.stamp(game.start) : Self.eastern(game.start)
        await takeDay(day)
        return Task.isCancelled ? nil : boards["\(game.league.path)|\(day)"]?.first { $0.id == game.id }
    }

    /// Games that may be on now, including those that began before midnight.
    func onNow() async -> [Game] {
        let day = Date().addingTimeInterval(-5 * 3600)
        await load(day: day)
        let stamp = Self.stamp(day)
        return League.all.flatMap { boards["\($0.path)|\(stamp)"] ?? [] }
    }

    func loadMine() async {
        await adoptTeams()
        // Yesterday and today come first.
        let days = Self.week.map(Self.stamp), leagues = choices.needed
        func wanted(_ days: [String]) -> [String] { days.flatMap { day in leagues.map { "\($0.path)|\(day)" } } }
        await load(wanted(Array(days.prefix(2))))
        guard !Task.isCancelled, !unreachable else { return }
        await load(wanted(Array(days.dropFirst(2))), quietly: true)
    }

    /// Yesterday to six days ahead.
    private static var week: [Date] { (-1...6).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: Date()) } }

    /// Home, the player and the scores in it can all want the same day at the same moment. It is asked for once, and they wait for it.
    private func load(_ wanted: [String], quietly: Bool = false) async {
        let others = Set(wanted).intersection(underway)
        await ask(others.isEmpty ? wanted : wanted.filter { !others.contains($0) }, quietly)
        guard !others.isEmpty else { return }
        while !Task.isCancelled, !others.isDisjoint(with: underway) { try? await Task.sleep(for: .milliseconds(100)) }
        // Whoever asked may have left before the answer came. What did come isn't asked for again.
        if !Task.isCancelled { await ask(wanted.filter { others.contains($0) }, quietly) }
    }

    /// Asks again every half minute while a league has a game on, otherwise every five. Days to come hardly change, so those wait an hour,
    /// and so does everything while scores are hidden.
    private func ask(_ wanted: [String], _ quietly: Bool) async {
        let now = Date(), hides = hidesScores, made = samples
        // What has begun since then is on, also without asking.
        if hides { dropScores() }
        let due = wanted.filter { key in
            guard let last = fetched[key] else { return missed[key].map { now.timeIntervalSince($0) > (hides ? 300 : 25) } ?? true }
            if hides { return now.timeIntervalSince(last) > 3600 }
            let games = boards[key] ?? []
            let busy = games.contains { $0.state == .live || $0.state == .upcoming && $0.start < now.addingTimeInterval(120) }
            // Most leagues are out of season most of the time.
            return now.timeIntervalSince(last) > (busy ? 25 : quietly ? 3600 : games.isEmpty ? 1800 : 300)
        }
        guard !due.isEmpty else { return }
        let keys = Set(due)
        underway.formUnion(keys)
        defer { underway.subtract(keys) }
        if !quietly { loading = true }
        // A day comes with every league in it, so one answer settles all that is wanted of it.
        func day(_ key: String) -> String { key.split(separator: "|").last.map(String.init) ?? "" }
        let stamps = Set(due.map { day($0) }).sorted()
        // The first alone, to see that the server answers, then four at a time.
        var from = 0, size = 1
        while from < stamps.count, !Task.isCancelled {
            let batch = stamps[from..<min(from + size, stamps.count)]
            from += batch.count
            size = 4
            let answers = await withTaskGroup(of: (String, Bool).self) { group in
                for stamp in batch { group.addTask { (stamp, await self.takeDay(stamp)) } }
                var all: [(String, Bool)] = []
                for await answer in group { all.append(answer) }
                return all
            }
            let now = Date()
            guard !Task.isCancelled, made == samples else { break }
            for (stamp, worked) in answers {
                for key in wanted where day(key) == stamp {
                    if worked { fetched[key] = now; missed[key] = nil } else { missed[key] = now }
                }
            }
            // The rest of the week won't answer either.
            if answers.contains(where: { !$0.1 }) { break }
        }
        if !quietly { loading = false }
        if !Task.isCancelled, !quietly, made == samples { unreachable = misses > 0 && wanted.allSatisfy { boards[$0] == nil } }
    }

    // MARK: Thor's own server

    /// Fetches one day. When that fails, the games stay, or come from the last time, and only their scores go.
    @discardableResult private func takeDay(_ stamp: String) async -> Bool {
        let shelf = "scores|\(Self.shelf(stamp))", made = samples
        if let data = try? await Self.fetchFromServer("v1/day/\(stamp).json", made), let day = await Task.detached(operation: { try? ScoresFeed.day(data) }).value {
            guard !Task.isCancelled, made == samples else { return false }
            misses = 0
            if notice != day.notice { notice = day.notice }
            if scoresDown != day.scoresDown { scoresDown = day.scoresDown }
            put(day, on: stamp)
            if !Demo.isOn, !made { Task.detached { Kept.shelf.write(KeptDay(stamp: stamp, data: data), shelf) } }
            return true
        }
        guard !Task.isCancelled, made == samples else { return false }
        misses += 1
        if !boards.keys.contains(where: { $0.hasSuffix("|" + stamp) }),
           let day = await Task.detached(operation: { Self.kept(shelf, stamp) }).value {
            scoresDown = true
            put(day, on: stamp)
        }
        // One lost answer is no downtime.
        if misses > 1, !scoresDown { scoresDown = true }
        if misses > 1, notice != nil { notice = nil }
        if scoresDown { dropScores() }
        return false
    }

    private struct KeptDay: Codable { let stamp: String; let data: Data }

    private nonisolated static func kept(_ shelf: String, _ stamp: String) -> ScoresFeed.Day? {
        guard let kept = Kept.shelf.read(shelf, as: KeptDay.self)?.list, kept.stamp == stamp else { return nil }
        return try? ScoresFeed.day(kept.data)
    }

    /// Sixteen places, used in turn, so that old days don't pile up.
    private static func shelf(_ stamp: String) -> Int { (Int(stamp.suffix(2)) ?? 0) % 16 }

    private func put(_ day: ScoresFeed.Day, on stamp: String) {
        let now = Date()
        // Thor can stay open for weeks. Days long gone don't have to stay with it.
        let oldest = Self.stamp(now.addingTimeInterval(-4 * 86_400))
        var next = boards.filter { ($0.key.split(separator: "|").last ?? "") >= oldest }
        for league in League.all {
            let games = day.games[league.path] ?? []
            next["\(league.path)|\(stamp)"] = scoresDown || hidesScores ? games.map { $0.withoutScore(at: now, patient: hidesScores) } : games
        }
        if next != boards { boards = next }
    }

    private func dropScores() {
        let now = Date(), next = boards.mapValues { $0.map { $0.withoutScore(at: now, patient: hidesScores) } }
        if next != boards { boards = next }
    }

    /// Whoever picked their teams while Thor had another source keeps them.
    private func adoptTeams() async {
        guard ScoresFeed.isOn, !Demo.isOn, !samples, !choices.outdated.isEmpty, Date().timeIntervalSince(adopted) > 3600 else { return }
        adopted = Date()
        let whose = profile
        for path in choices.outdated.sorted() {
            guard let data = try? await Self.fetchFromServer("v1/teams/\(path).json", false), let known = try? ScoresFeed.teams(data, league: path) else { continue }
            guard profile == whose, !samples else { adopted = .distantPast; return }
            edit { $0.adopt(known) }
        }
    }

    private nonisolated static func fetchFromServer(_ path: String, _ made: Bool) async throws -> Data {
        if made { return SampleGames.reply(path) }
        guard let base = Demo.isOn ? URL(string: "http://scores.invalid") : ScoresFeed.address else { throw URLError(.badURL) }
        // Asks whether anything changed, and costs next to nothing when not.
        let request = URLRequest(url: base.appendingPathComponent(path), cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 12)
        let (data, response) = try await (Demo.isOn ? Demo.session : URLSession.shared).data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    // MARK: Tables and teams

    func findTables() async {
        let made = samples
        guard withTable == nil, let data = try? await Self.fetchFromServer("v1/tables.json", made), let found = try? ScoresFeed.tables(data), made == samples else { return }
        withTable = found
    }

    func table(_ league: League) async throws -> Standings {
        if let hit = tables[league.path], Date().timeIntervalSince(hit.fetched) < 900 { return hit.table }
        let made = samples
        let table = try ScoresFeed.table(try await Self.fetchFromServer("v1/table/\(league.path).json", made), league: league)
        if made == samples { tables[league.path] = (Date(), table) }
        return table
    }

    func teams(_ league: League) async throws -> [Team] {
        if let hit = teamLists[league.path] { return hit }
        let made = samples
        let list = try ScoresFeed.teams(try await Self.fetchFromServer("v1/teams/\(league.path).json", made), league: league.path).map(\.team).sorted { $0.name < $1.name }
        if made == samples { teamLists[league.path] = list }
        return list
    }

    private static func stamp(_ date: Date) -> String { written(date, Calendar(identifier: .gregorian)) }

    private static func eastern(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        if let zone = TimeZone(identifier: "America/New_York") { calendar.timeZone = zone }
        return written(date, calendar)
    }

    private static func written(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
