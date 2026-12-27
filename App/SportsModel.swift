import SwiftUI

/// Schedules, scores and tables, from ESPN's free public feed, and what the user follows.
/// While ESPN doesn't answer, scores come from elsewhere: see BackupScores.
@MainActor @Observable
final class SportsModel {
    private(set) var choices: SportsChoices { didSet { forget() } }
    private(set) var boards: [String: [Game]] = [:] { didSet { forget() } }
    private(set) var loading = false
    /// Set when nothing at all could be loaded.
    private(set) var unreachable = false
    /// Some of what is on show didn't come from ESPN.
    private(set) var onBackup = false

    /// ESPN answered nothing at all, so it isn't asked again until then.
    @ObservationIgnored private var espnRests = Date.distantPast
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
    func use(profile id: String) {
        guard !Demo.isOn else { return }
        profile = id
        choices = UserDefaults.standard.data(forKey: Self.key(id)).flatMap { try? JSONDecoder().decode(SportsChoices.self, from: $0) } ?? SportsChoices()
    }

    func edit(_ change: (inout SportsChoices) -> Void) {
        change(&choices)
        guard !Demo.isOn, let data = try? JSONEncoder().encode(choices) else { return }
        UserDefaults.standard.set(data, forKey: Self.key(profile))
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
        await load(list.map { ($0, "\($0.path)|\(stamp)", "dates=\(stamp)") })
    }

    /// One game as it is this moment.
    func fresh(_ game: Game) async -> Game? {
        let league = game.league, stamp = Self.stamp(game.start), key = "\(league.path)|\(stamp)"
        var games = espnRests > Date() ? nil : await Self.espn(league, "dates=\(stamp)")
        if games == nil, !Task.isCancelled { games = await backup(league, day: stamp) }
        guard let games, !Task.isCancelled else { return nil }
        fetched[key] = Date()
        if boards[key] != games { boards[key] = games }
        return games.first { $0.id == game.id }
    }

    /// Games that may be on now, including those that began before midnight.
    func onNow() async -> [Game] {
        let day = Date().addingTimeInterval(-5 * 3600)
        await load(day: day)
        let stamp = Self.stamp(day)
        return League.all.flatMap { boards["\($0.path)|\(stamp)"] ?? [] }
    }

    func loadMine() async {
        // One day at a time, since the feed no longer takes a range of dates. Yesterday and today come first.
        let days = Self.week.map(Self.stamp), leagues = choices.needed
        func wanted(_ days: [String]) -> [(league: League, key: String, dates: String)] {
            days.flatMap { day in leagues.map { ($0, "\($0.path)|\(day)", "dates=\(day)") } }
        }
        await load(wanted(Array(days.prefix(2))))
        guard !Task.isCancelled, !unreachable else { return }
        await load(wanted(Array(days.dropFirst(2))), quietly: true)
    }

    /// Yesterday to six days ahead.
    private static var week: [Date] { (-1...6).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: Date()) } }

    /// Home, the player and the scores in it can all want the same day at the same moment. It is asked for once, and they wait for it.
    private func load(_ wanted: [(league: League, key: String, dates: String)], quietly: Bool = false) async {
        let others = Set(wanted.map(\.key)).intersection(underway)
        await ask(others.isEmpty ? wanted : wanted.filter { !others.contains($0.key) }, quietly)
        guard !others.isEmpty else { return }
        while !Task.isCancelled, !others.isDisjoint(with: underway) { try? await Task.sleep(for: .milliseconds(100)) }
        // Whoever asked may have left before the answer came. What did come isn't asked for again.
        if !Task.isCancelled { await ask(wanted.filter { others.contains($0.key) }, quietly) }
    }

    /// Asks again every half minute while a league has a game on, otherwise every five. Days to come hardly change, so those wait an hour.
    private func ask(_ wanted: [(league: League, key: String, dates: String)], _ quietly: Bool) async {
        let now = Date()
        let due = wanted.filter { item in
            guard let last = fetched[item.key] else { return missed[item.key].map { now.timeIntervalSince($0) > 25 } ?? true }
            let games = boards[item.key] ?? []
            let busy = games.contains { $0.state == .live || $0.state == .upcoming && $0.start < now.addingTimeInterval(120) }
            // Most leagues are out of season most of the time.
            return now.timeIntervalSince(last) > (busy ? 25 : quietly ? 3600 : games.isEmpty ? 1800 : 300)
        }
        guard !due.isEmpty else { return }
        let keys = Set(due.map(\.key))
        underway.formUnion(keys)
        defer { underway.subtract(keys) }
        if !quietly { loading = true }
        var worked = 0, arrived: [String: [Game]] = [:], shown = Date(), failed: [(league: League, key: String, dates: String)] = []
        let resting = espnRests > now
        // A week of several leagues is dozens of answers. Pages redraw for a handful of them at a time, not for each.
        func show() {
            shown = Date()
            guard !arrived.isEmpty else { return }
            boards.merge(arrived) { _, new in new }
            arrived = [:]
        }
        func take(_ item: (league: League, key: String, dates: String), _ games: [Game]) {
            worked += 1
            fetched[item.key] = Date()
            missed[item.key] = nil
            if boards[item.key] != games { arrived[item.key] = games }
            if Date().timeIntervalSince(shown) > 0.3 { show() }
        }
        if resting { failed = due } else {
            await withTaskGroup(of: (Int, [Game]?).self) { group in
                // With everything switched on there are a hundred to ask for. A few at a time keeps ESPN friendly.
                var waiting = due.indices.makeIterator()
                func ask() {
                    guard let i = waiting.next() else { return }
                    let item = due[i]
                    group.addTask { (i, await Self.espn(item.league, item.dates)) }
                }
                for _ in 0..<12 { ask() }
                for await (i, games) in group {
                    guard !Task.isCancelled else { continue }
                    ask()
                    if let games { take(due[i], games) } else { failed.append(due[i]) }
                }
            }
            show()
            guard !Task.isCancelled else { if !quietly { loading = false }; return }
            // One league without an answer is that league's trouble. None at all is ESPN's.
            if worked == 0, due.count > 2 { espnRests = Date().addingTimeInterval(180) }
        }
        // Days to come can wait until ESPN is back.
        let gaps = quietly ? [] : failed.filter { BackupScores.covers($0.league) }
        if !gaps.isEmpty {
            await withTaskGroup(of: (Int, [Game]?).self) { group in
                for (i, item) in gaps.enumerated() {
                    let day = item.key.split(separator: "|").last.map(String.init) ?? ""
                    group.addTask { (i, await self.backup(item.league, day: day)) }
                }
                for await (i, games) in group {
                    guard !Task.isCancelled else { continue }
                    if let games { take(gaps[i], games) }
                }
            }
            show()
        }
        for item in failed where fetched[item.key].map({ $0 < now }) ?? true { missed[item.key] = Date() }
        if !quietly, !Task.isCancelled {
            let borrowed = !gaps.isEmpty && worked > 0 && failed.count > due.count / 2
            if onBackup != borrowed { onBackup = borrowed }
        }
        if !quietly { loading = false }
        if !Task.isCancelled, !quietly { unreachable = worked == 0 && wanted.allSatisfy { boards[$0.key] == nil } }
    }

    func table(_ league: League) async throws -> Standings {
        if let hit = tables[league.path], Date().timeIntervalSince(hit.fetched) < 900 { return hit.table }
        let data = try await Self.fetch("apis/v2/sports/\(league.path)/standings")
        let table = try await Task.detached { try Standings.parse(data, league: league) }.value
        tables[league.path] = (Date(), table)
        return table
    }

    func teams(_ league: League) async throws -> [Team] {
        if let hit = teamLists[league.path] { return hit }
        let data = try await Self.fetch("apis/site/v2/sports/\(league.path)/teams?limit=1000"), path = league.path
        let list = try await Task.detached { try TeamList.parse(data, league: path) }.value
        teamLists[league.path] = list
        return list
    }

    private nonisolated static func espn(_ league: League, _ dates: String) async -> [Game]? {
        let extra = league.query.isEmpty ? "limit=200" : league.query
        guard let data = try? await fetch("apis/site/v2/sports/\(league.path)/scoreboard?\(dates)&\(extra)") else { return nil }
        return try? Scoreboard.parse(data, league: league).games
    }

    /// One league's day from the other feed, fitted onto what is known here.
    private func backup(_ league: League, day: String) async -> [Game]? {
        guard !Demo.isOn, let url = BackupScores.address(league, day: day) else { return nil }
        let games = boards.filter { $0.key.hasPrefix(league.path + "|") }.flatMap(\.value)
        var seen = Set<String>()
        let teams = (choices.teams.filter { $0.league == league.path } + (teamLists[league.path] ?? []) + games.flatMap(\.sides).map(\.team))
            .filter { seen.insert($0.id).inserted }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return await Task.detached { try? BackupScores.parse(data, league: league, teams: teams, games: games) }.value
    }

    private nonisolated static func fetch(_ path: String) async throws -> Data {
        // The second address has the same feed, for when the first turns this network away.
        for host in ["site.api.espn.com", "site.web.api.espn.com"] {
            guard let url = URL(string: "https://\(host)/\(path)") else { throw URLError(.badURL) }
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            let (data, response) = try await (Demo.isOn ? Demo.session : URLSession.shared).data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode
            if code == 200 { return data }
            guard code == 403 || code == 429 else { break }
        }
        throw URLError(.badServerResponse)
    }

    private static func stamp(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
