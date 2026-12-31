import Foundation

/// How the page with movies and TV shows is laid out.
enum TitleLook: String, Codable, CaseIterable {
    case shelves, bar, side, tiles
    var name: String {
        switch self {
        case .shelves: return "Shelves"
        case .bar: return "Filter bar"
        case .side: return "Filters on the side"
        case .tiles: return "Genre tiles"
        }
    }
    var note: String {
        switch self {
        case .shelves: return "New, best rated and one row per genre, with the highlighted title on top"
        case .bar: return "Everything in one grid, with sorting and filters above it"
        case .side: return "The same grid, with the filters always in sight"
        case .tiles: return "Pick a genre, a year or one of your playlist's categories first"
        }
    }
}

enum TitleKind: String, CaseIterable {
    case all, movies, series
    var name: String {
        switch self {
        case .all: return "All"
        case .movies: return "Movies"
        case .series: return "TV shows"
        }
    }
}

enum TitleSort: String, CaseIterable {
    case added, rated, newest, oldest, title
    /// As a Jellyfin server has them, which for a list of what is popular is the point of it.
    case listed
    var name: String {
        switch self {
        case .added: return "Recently added"
        case .rated: return "Best rated"
        case .newest: return "Newest"
        case .oldest: return "Oldest"
        case .title: return "A to Z"
        case .listed: return "Your server's order"
        }
    }
}

enum Genre: String, CaseIterable, Hashable, Sendable {
    case action, adventure, animation, comedy, crime, documentary, drama, family, fantasy, history, horror, music, mystery, reality, romance, science, sport, thriller, war, western

    var name: String {
        switch self {
        case .science: return "Science fiction"
        case .sport: return "Sports"
        default: return rawValue.capitalized
        }
    }

    /// How providers write them.
    private var words: [String] {
        switch self {
        case .action: return ["action"]
        case .adventure: return ["adventure", "adventures"]
        case .animation: return ["animation", "animated", "anime", "cartoon", "cartoons"]
        case .comedy: return ["comedy", "comedies", "comedia", "stand up", "standup"]
        case .crime: return ["crime"]
        case .documentary: return ["documentary", "documentaries", "docu", "docs"]
        case .drama: return ["drama", "dramas"]
        case .family: return ["family", "kids", "children"]
        case .fantasy: return ["fantasy"]
        case .history: return ["history", "historical"]
        case .horror: return ["horror"]
        case .music: return ["music", "musical", "musicals", "concert", "concerts"]
        case .mystery: return ["mystery"]
        case .reality: return ["reality"]
        case .romance: return ["romance", "romantic"]
        case .science: return ["science fiction", "sci fi", "scifi"]
        case .sport: return ["sport", "sports"]
        case .thriller: return ["thriller", "thrillers", "suspense"]
        case .war: return ["war"]
        case .western: return ["western", "westerns"]
        }
    }

    private static let known: [(genre: Genre, words: [String])] = allCases.map { one in (one, one.words.map { " \($0) " }) }

    /// Every genre a text names, such as "Action & Adventure, Sci-Fi" or a category called "US | COMEDY MOVIES".
    static func of(_ text: String) -> [Genre] {
        let plain = " " + text.lowercased().split { !$0.isLetter }.joined(separator: " ") + " "
        return known.filter { one in one.words.contains { plain.contains($0) } }.map(\.genre)
    }
}

/// Some years under one name: a single one, or a decade.
struct YearSpan: Hashable, Sendable {
    let name: String
    let years: ClosedRange<Int>

    static func choices(now: Int) -> [YearSpan] {
        let near = (0..<6).map { YearSpan(name: String(now - $0), years: (now - $0)...(now - $0)) }
        let decade = (now - 6) / 10 * 10
        let far = stride(from: decade, through: 1960, by: -10).map { YearSpan(name: "\($0)s", years: $0...($0 + 9)) }
        return near + far + [YearSpan(name: "Before 1960", years: 0...1959)]
    }
}

/// What a movie or show can be sorted and filtered by, worked out once for the whole list.
struct TitleFacts: Equatable, Sendable {
    let id: String
    /// For sorting by name, and for telling the same title in two categories apart from two titles.
    let key: String
    /// For searching.
    let plain: String
    let year: Int?
    let genres: [Genre]
    let rating: Double
    /// When the provider added it, in seconds since 1970. 0 when it doesn't say.
    let added: Int
    let isSeries: Bool
    /// See TitleFilter.mark.
    let group: String?
    /// All its groups with its place in each, where it can be in several: only on a Jellyfin server. A provider names one.
    var spots: [String: Int] = [:]

    /// Without a genre of its own, a title has the one its category is named after.
    /// `genres` reads a text's genres. Over a whole library the same few texts come up again and again, so the caller can remember them.
    init(id: String, title: String, year: Int?, genre: String?, rating: String?, added: Int?, isSeries: Bool, group: String?, groupName: String?, now: Int,
         genres read: (String) -> [Genre] = Genre.of) {
        self.id = id
        // Folding is slow over a whole library, and for plain letters it is only the small ones.
        key = (title.utf8.allSatisfy { $0 < 128 } ? title.lowercased() : title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil))
            .trimmingCharacters(in: .whitespaces)
        plain = TitleWords.plain(title)
        self.year = year ?? Self.year(in: title, now: now)
        let own = genre.map(read) ?? []
        genres = own.isEmpty ? groupName.map(read) ?? [] : own
        let score = rating.flatMap(Double.init) ?? 0
        // A perfect score only means that hardly anyone has voted.
        self.rating = score > 9.6 ? 0 : score
        self.added = added ?? 0
        self.isSeries = isSeries
        self.group = group
    }

    /// The year behind a title: "Heat (1995)", "Heat [1995]" or "Heat - 1995". Never one that belongs to the name, as in "Blade Runner 2049".
    static func year(in title: String, now: Int) -> Int? {
        let parts = title.split(omittingEmptySubsequences: true) { !$0.isNumber }
        for part in parts.reversed() where part.count == 4 {
            guard let year = Int(part), (1890...(now + 1)).contains(year), part.startIndex > title.startIndex else { continue }
            let before = title[..<part.startIndex]
            if before.last == "(" || before.last == "[" || before.hasSuffix("- ") || before.hasSuffix("| ") { return year }
        }
        return nil
    }
}

struct TitleFilter: Equatable, Sendable {
    var kind = TitleKind.all
    var sort = TitleSort.added
    var genre: Genre?
    var years: YearSpan?
    /// A category of the playlist, as "movies|12".
    var group: String?
    /// Leaves out what was finished or started.
    var unseen = false

    /// Categories of movies and of shows have the same numbers.
    static func mark(_ id: String, series: Bool) -> String { (series ? "series|" : "movies|") + id }

    func takes(_ one: TitleFacts, seen: Set<String> = []) -> Bool {
        if kind != .all, one.isSeries != (kind == .series) { return false }
        if let genre, !one.genres.contains(genre) { return false }
        if let years { guard let year = one.year, years.years.contains(year) else { return false } }
        if let group, one.group != group, one.spots[group] == nil { return false }
        return !unseen || !seen.contains(one.id)
    }

    /// Anime stays out of everything but Animation and the playlist's own categories, or it fills the rest.
    func keeps(_ one: TitleFacts, _ anime: Set<String>) -> Bool { genre == .animation || (genre == nil && group != nil) || !anime.contains(one.id) }

    /// The places of what fits, in order.
    func pick(_ all: [TitleFacts], seen: Set<String> = []) -> [Int] {
        let fits = all.indices.filter { takes(all[$0], seen: seen) }
        // Those that lack what is sorted by come last, and equals keep the provider's order.
        func sorted(_ comes: (TitleFacts, TitleFacts) -> Bool) -> [Int] {
            fits.sorted { a, b in comes(all[a], all[b]) || (!comes(all[b], all[a]) && a < b) }
        }
        switch sort {
        case .added: return sorted { $0.added != $1.added ? $0.added > $1.added : ($0.year ?? 0) > ($1.year ?? 0) }
        case .rated: return sorted { $0.rating > $1.rating }
        case .newest: return sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        case .oldest: return sorted { ($0.year ?? 9999) < ($1.year ?? 9999) }
        case .title: return sorted { $0.key < $1.key }
        case .listed:
            guard let group else { return fits }
            return sorted { ($0.spots[group] ?? .max) < ($1.spots[group] ?? .max) }
        }
    }
}

/// One row on the page, and what "View all" shows.
struct TitleShelf: Equatable, Sendable {
    let name: String
    let filter: TitleFilter
    let places: [Int]

    private static let most = 30

    /// New ones, the best rated, and a row per genre. Without genres it is the playlist's own categories.
    /// With `byGroup` it is nothing but the groups, each in the server's order.
    static func plan(_ all: [TitleFacts], kind: TitleKind, groups: [(id: String, name: String)], byGroup: Bool = false, anime: Set<String> = []) -> [TitleShelf] {
        var shelves: [TitleShelf] = []
        func add(_ name: String, _ filter: TitleFilter) {
            // The same title in 4K and HD, or in two categories, is one here.
            var names = Set<String>(), places: [Int] = []
            for i in filter.pick(all) where places.count < most && filter.keeps(all[i], anime) && names.insert(all[i].key).inserted { places.append(i) }
            if !places.isEmpty { shelves.append(TitleShelf(name: name, filter: filter, places: places)) }
        }
        if byGroup {
            for group in turns(groups).prefix(30) { add(group.name, TitleFilter(kind: kind, sort: .listed, group: group.id)) }
            return shelves
        }
        let mixed = kind == .all && all.contains(where: \.isSeries) && all.contains { !$0.isSeries }
        for one in mixed ? [TitleKind.movies, .series] : [kind] {
            let what = one == .movies ? "movies" : one == .series ? "TV shows" : "titles"
            add(mixed ? "New \(what)" : "Recently added", TitleFilter(kind: one))
        }
        // One pass over the list for all genres.
        var count: [Genre: Int] = [:], rated = 0
        for one in all where kind == .all || one.isSeries == (kind == .series) {
            for genre in one.genres { count[genre, default: 0] += 1 }
            if one.rating > 0 { rated += 1 }
        }
        if rated >= 6 { add("Best rated", TitleFilter(kind: kind, sort: .rated)) }
        let genres = Genre.allCases.filter { count[$0, default: 0] >= 6 }.sorted { count[$0, default: 0] > count[$1, default: 0] }
        if genres.count >= 3 {
            for genre in genres.prefix(14) { add(genre.name, TitleFilter(kind: kind, sort: .newest, genre: genre)) }
        } else {
            for group in groups.prefix(14) { add(group.name, TitleFilter(kind: kind, group: group.id)) }
        }
        return shelves
    }

    /// Movies and shows take turns, or the shows would all be at the bottom. Where both have a "Popular", the name says which is which.
    private static func turns(_ groups: [(id: String, name: String)]) -> [(id: String, name: String)] {
        let series = groups.filter { $0.id.hasPrefix("series|") }, movies = groups.filter { !$0.id.hasPrefix("series|") }
        let twice = Set(series.map { $0.name.lowercased() }).intersection(movies.map { $0.name.lowercased() })
        var out: [(id: String, name: String)] = []
        for i in 0..<max(movies.count, series.count) {
            for (list, what) in [(movies, "movies"), (series, "TV shows")] where list.indices.contains(i) {
                let one = list[i]
                out.append((id: one.id, name: twice.contains(one.name.lowercased()) ? "\(one.name) · \(what)" : one.name))
            }
        }
        return out
    }
}
