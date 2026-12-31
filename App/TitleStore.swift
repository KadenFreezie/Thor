import SwiftUI

/// All movies and shows, with what they can be sorted by. Kept between visits: a list of tens of thousands takes a moment.
@MainActor @Observable
final class TitleStore {
    /// A category of the playlist. Its ID says whether it is one of movies or of shows.
    struct Group: Equatable, Sendable {
        let id: String
        let name: String
        let series: Bool
    }

    private(set) var titles: [Title] = []
    private(set) var facts: [TitleFacts] = []
    private(set) var groups: [Group] = []
    /// Those from a category named after it.
    private(set) var anime: Set<String> = []
    private(set) var loading = false
    private(set) var error: String?
    /// What the lists on show were made from.
    private(set) var stamp = ""
    /// Whose titles these are: the playlists', or a Jellyfin server's.
    private(set) var source = ""

    func load(_ model: AppModel) async {
        let movies = model.shows(.movie), series = model.shows(.series), from = model.titleSource
        let wanted = "\(model.generation)|\(model.listRound)|\(movies)|\(series)|\(model.profile.id)|\(model.lineup)|\(from)"
        guard wanted != stamp else { return }
        if source != from {
            // The old ones can't be opened any more, and may be somebody else's. Otherwise they stay until the new ones are there.
            if !titles.isEmpty {
                model.rearrange()
                titles = []
                facts = []
                anime = []
                groups = []
                stamp = ""
            }
            source = from
        }
        loading = true
        defer { if !Task.isCancelled { loading = false } }
        error = nil
        var all: [Title] = [], found: [Group] = [], trouble: String?
        for section in [Catalogue.movies, .series] where section == .movies ? movies : series {
            do {
                let list = try await model.groups(section)
                all += try await model.titles(section, nil)
                found += list.map { Group(id: TitleFilter.mark($0.id, series: section == .series), name: $0.name, series: section == .series) }
            } catch {
                guard !Task.isCancelled else { return }
                trouble = error.localizedDescription
            }
        }
        guard !Task.isCancelled, from == model.titleSource else { return }
        // Something is better than nothing: movies still show when the shows didn't come.
        if all.isEmpty, let trouble { error = trouble; return }
        let members = model.jellyfin == nil ? [:] : model.jelly.members
        let raw = all, known = found, now = Calendar.current.component(.year, from: Date())
        let made = await Task.detached(priority: .userInitiated) { Self.sift(raw, known, members, now) }.value
        guard !Task.isCancelled, from == model.titleSource else { return }
        titles = made.titles
        facts = made.facts
        anime = made.anime
        groups = known
        stamp = trouble == nil ? wanted : wanted + "|partly"
    }

    /// Some lists name the same title twice, and nothing in a grid may be there twice.
    private nonisolated static func sift(_ raw: [Title], _ groups: [Group], _ members: [String: [String]], _ now: Int) -> (titles: [Title], facts: [TitleFacts], anime: Set<String>) {
        let names = Dictionary(groups.map { ($0.id, $0.name) }) { a, _ in a }
        // By title: the groups it is in, and where in each. Empty for a provider's lists.
        var spots: [String: [(group: String, place: Int)]] = [:]
        for (group, ids) in members { for (place, id) in ids.enumerated() { spots[id, default: []].append((group: group, place: place)) } }
        var titles: [Title] = [], facts: [TitleFacts] = [], seen = Set<String>(), anime = Set<String>()
        titles.reserveCapacity(raw.count)
        facts.reserveCapacity(raw.count)
        var read: [String: [Genre]] = [:]
        func genres(_ text: String) -> [Genre] {
            if let known = read[text] { return known }
            let found = Genre.of(text)
            read[text] = found
            return found
        }
        for title in raw where seen.insert(title.id).inserted {
            var one: TitleFacts, said: String?
            switch title {
            case .movie(let m):
                said = m.genre
                one = TitleFacts(id: title.id, title: m.title, year: m.year, genre: m.genre, rating: m.rating, added: m.added, isSeries: false, group: m.group.map { TitleFilter.mark($0, series: false) },
                                 groupName: m.group.flatMap { names[TitleFilter.mark($0, series: false)] }, now: now, genres: genres)
            case .series(let s):
                said = s.genre
                one = TitleFacts(id: title.id, title: s.title, year: s.year, genre: s.genre, rating: s.rating, added: s.added, isSeries: true, group: s.group.map { TitleFilter.mark($0, series: true) },
                                 groupName: s.group.flatMap { names[TitleFilter.mark($0, series: true)] }, now: now, genres: genres)
            }
            if let found = spots[title.id] {
                for spot in found { one.spots[TitleFilter.mark(spot.group, series: one.isSeries)] = spot.place }
            }
            if one.group.map({ Anime.names(names[$0]) }) == true || Anime.names(said) { anime.insert(title.id) }
            titles.append(title)
            facts.append(one)
        }
        return (titles, facts, anime)
    }
}

/// What the page asks for, and what it gets. Worked out away from the main thread.
struct TitleQuery: Equatable, Sendable {
    var stamp = ""
    var look = TitleLook.shelves
    var filter = TitleFilter()
    var words = ""
    /// How many titles were finished or started.
    var seen = 0
    /// Every group has a row of its own, see AppModel.titlesByGroup.
    var byGroup = false
    /// The first page of Discover has the rows and the genres.
    var discover = false
}

struct TitleAnswer: Sendable {
    struct Shelf: Identifiable, Sendable {
        let name: String
        let filter: TitleFilter
        let titles: [Title]
        var id: String { "\(filter.kind.rawValue)|\(filter.group ?? "")|\(name)" }
    }
    struct Tile: Identifiable, Sendable {
        let name: String
        /// A genre tile goes through several posters, the others have one.
        let arts: [String]
        let filter: TitleFilter
        var id: String { name + (filter.group ?? "") }
    }

    /// What this answers.
    var query: TitleQuery?
    var shelves: [Shelf] = []
    var titles: [Title] = []
    /// How many of each genre there are with the other filters as they are.
    var genres: [Genre: Int] = [:]
    var tiles: [Tile] = [], years: [Tile] = [], groups: [Tile] = []

    /// The posters of each genre tile: the best rated that fit, movies before shows, and no title on two tiles.
    /// Anime is only for the tiles that nothing else fits.
    private static func posters(_ kind: TitleKind, _ titles: [Title], _ facts: [TitleFacts], _ anime: Set<String>) -> [Genre: [String]] {
        let rated = TitleFilter(kind: kind, sort: .rated).pick(facts)
        var found: [Genre: [String]] = [:], names = Set<String>(), used = Set<String>()
        // Shows only fill the tiles that no movie fits.
        for (series, drawn) in [(false, false), (true, false), (false, true), (true, true)] {
            let empty = Set(Genre.allCases.filter { found[$0] == nil })
            for i in rated where facts[i].isSeries == series && anime.contains(facts[i].id) == drawn {
                guard let art = titles[i].art, !art.isEmpty, !used.contains(art), !names.contains(facts[i].plain),
                      let genre = facts[i].genres.filter({ empty.contains($0) && found[$0, default: []].count < 6 })
                          .min(by: { found[$0, default: []].count < found[$1, default: []].count }) else { continue }
                found[genre, default: []].append(art)
                used.insert(art)
                names.insert(facts[i].plain)
            }
        }
        return found
    }

    static func find(_ query: TitleQuery, _ titles: [Title], _ facts: [TitleFacts], _ groups: [TitleStore.Group], _ seen: Set<String>, anime: Set<String>, now: Int) -> TitleAnswer {
        var out = TitleAnswer(query: query)
        let filter = query.filter, fitting = groups.filter { filter.kind == .all || $0.series == (filter.kind == .series) }
        if !query.words.isEmpty {
            let words = TitleWords.of(query.words)
            guard !words.isEmpty else { return out }
            let hits = TitleFilter(kind: filter.kind).pick(facts).filter { i in words.allSatisfy { facts[i].plain.contains($0) } }
            // Names that begin with what was typed come first.
            let first = words[0]
            let (near, far) = (hits.filter { facts[$0].plain.hasPrefix(first) }, hits.filter { !facts[$0].plain.hasPrefix(first) })
            out.titles = (near + far).prefix(120).map { titles[$0] }
            return out
        }
        if query.look == .tiles || query.look == .shelves || query.discover {
            // The best rated title with a picture stands for each.
            let best = TitleFilter(kind: filter.kind, sort: .rated).pick(facts).filter { titles[$0].art != nil }
            func tile(_ name: String, _ change: (inout TitleFilter) -> Void) -> Tile? {
                var one = TitleFilter(kind: filter.kind, sort: .newest)
                change(&one)
                if let i = best.first(where: { one.takes(facts[$0]) && one.keeps(facts[$0], anime) }) { return Tile(name: name, arts: titles[i].art.map { [$0] } ?? [], filter: one) }
                // No tile that would open an empty page.
                return facts.contains { one.takes($0) && one.keeps($0, anime) } ? Tile(name: name, arts: [], filter: one) : nil
            }
            let found = posters(filter.kind, titles, facts, anime)
            out.tiles = Genre.allCases.compactMap { genre in
                let one = TitleFilter(kind: filter.kind, sort: .newest, genre: genre)
                return facts.contains { one.takes($0) && one.keeps($0, anime) } ? Tile(name: genre.name, arts: found[genre] ?? [], filter: one) : nil
            }
            // Discover's first page has only the genres. The others go through the whole list once per tile.
            if query.look == .tiles {
                out.years = YearSpan.choices(now: now).compactMap { span in tile(span.name) { $0.years = span } }
                out.groups = fitting.compactMap { group in tile(group.name) { $0.group = group.id; $0.sort = query.byGroup ? .listed : .added } }
            }
        }
        switch query.look {
        case .shelves:
            out.shelves = TitleShelf.plan(facts, kind: filter.kind, groups: fitting.map { ($0.id, $0.name) }, byGroup: query.byGroup, anime: anime)
                .map { Shelf(name: $0.name, filter: $0.filter, titles: $0.places.map { titles[$0] }) }
        case .bar, .side:
            out.titles = filter.pick(facts, seen: seen).filter { filter.keeps(facts[$0], anime) }.map { titles[$0] }
            var wide = filter
            wide.genre = nil
            for one in facts where wide.takes(one, seen: seen) {
                for genre in one.genres where genre == .animation || !anime.contains(one.id) { out.genres[genre, default: 0] += 1 }
            }
        case .tiles: break
        }
        return out
    }
}
