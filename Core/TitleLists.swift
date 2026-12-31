import Foundation

// Rows of movies and shows that someone else keeps up to date: Trakt's public lists, which need no account, and whatever lists stand
// behind a link the viewer adds. Such a link leads to a page that names its lists, and each list is a page of titles.
// Only these two kinds of page are ever asked for. What else such an address may offer, streams above all, Thor doesn't look at.

/// Anime has rows of its own, but stays out of the big picture on Home and Discover.
enum Anime {
    /// The name of a genre, a list or a category. By the whole word: "animés" are cartoons in French.
    static func names(_ text: String?) -> Bool {
        text?.lowercased().split { !$0.isLetter && !$0.isNumber }.contains { $0 == "anime" || $0 == "animes" } ?? false
    }

    /// Hardly any server has a genre for it. Animation from Japan is what it comes down to.
    static func fits(genres: [String], countries: [String]) -> Bool {
        if genres.contains(where: { names($0) }) { return true }
        return genres.contains { $0.lowercased() == "animation" } && countries.contains { ["japan", "jp"].contains($0.lowercased()) }
    }
}

/// A title as a list names it. Whether there is anything to play for it is another question, see ListIndex.
struct ListedTitle: Codable, Equatable, Hashable, Sendable, Identifiable {
    let name: String
    let year: Int?
    let isSeries: Bool
    /// A number at IMDb, TMDB or wherever the list has it from. Only for telling titles apart.
    let mark: String
    let art: String?
    var isAnime = false
    var id: String { (isSeries ? "series|" : "movie|") + mark }
}

/// One list behind a link.
struct ListHead: Codable, Equatable, Sendable {
    let type: String
    let id: String
    let name: String

    /// "Popular" says too little where movies and shows both have one.
    func title(among all: [ListHead]) -> String {
        guard all.contains(where: { $0.name.lowercased() == name.lowercased() && $0.type != type }) else { return name }
        return name + (type == "movie" ? " movies" : type == "series" ? " TV shows" : " " + type)
    }
}

/// A link the viewer added. The address can hold keys of theirs, so it lives in the keychain and nowhere else.
struct ListLink: Codable, Equatable, Sendable, Identifiable {
    /// Without the page's name at the end.
    let address: String
    var name: String
    var lists: [ListHead]
    /// Gives nothing of the address away.
    var id: String { String(Backup.fingerprint(address).suffix(10)) }
    func key(_ list: ListHead) -> String { "\(id)|\(list.type)|\(list.id)" }

    /// What was typed or pasted, as an address to ask. Nil when it can't be one.
    static func clean(_ typed: String) -> String? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let scheme = text.range(of: "://") {
            let name = text[..<scheme.lowerBound].lowercased()
            // Such pages often hand out links with a scheme of their own, which stands for https.
            if name != "http" && name != "https" { text = "https://" + text[scheme.upperBound...] }
        } else {
            text = "https://" + text
        }
        for end in ["/manifest.json", "/configure"] where text.hasSuffix(end) { text = String(text.dropLast(end.count)) }
        while text.hasSuffix("/") { text.removeLast() }
        guard let host = URLComponents(string: text)?.host, host.contains(".") || host == "localhost" else { return nil }
        return text
    }

    static func page(_ address: String) -> URL? { URL(string: address + "/manifest.json") }

    func page(of list: ListHead) -> URL? {
        var free = CharacterSet.urlPathAllowed
        free.remove(charactersIn: "/?#")
        guard let type = list.type.addingPercentEncoding(withAllowedCharacters: free), let id = list.id.addingPercentEncoding(withAllowedCharacters: free) else { return nil }
        return URL(string: "\(address)/catalog/\(type)/\(id).json")
    }

    private struct Page: Decodable {
        struct Head: Decodable {
            struct Extra: Decodable { let name: String?; let isRequired: Bool? }
            let type: String
            let id: String
            let name: String?
            let extra: LossyList<Extra>?
            let extraRequired: [String]?
            /// Lists that want a word or a genre first are for searching, not for a row.
            var asks: Bool { extra?.items.contains { $0.isRequired == true } == true || extraRequired?.isEmpty == false }
        }
        let name: String?
        let catalogs: LossyList<Head>?
    }

    /// Nil when it isn't such a page. Channels are left out: those come from the viewer's playlist.
    static func read(_ data: Data, address: String) -> ListLink? {
        guard let page = try? JSONDecoder().decode(Page.self, from: data), let all = page.catalogs?.items else { return nil }
        var seen = Set<String>()
        let lists = all.filter { !$0.asks && !["tv", "channel", "events"].contains($0.type.lowercased()) && seen.insert($0.type + "|" + $0.id).inserted }
            .map { ListHead(type: $0.type, id: $0.id, name: $0.name.flatMap { $0.isEmpty ? nil : $0 } ?? $0.id) }
        return ListLink(address: address, name: page.name ?? "Your lists", lists: lists)
    }

    static func titles(_ data: Data, type: String) -> [ListedTitle] {
        struct Page: Decodable {
            struct One: Decodable { let id: String; let type: String?; let name: String?; let poster: String?; let releaseInfo: Loose?; let year: Loose? }
            let metas: LossyList<One>?
        }
        var seen = Set<String>()
        return ((try? JSONDecoder().decode(Page.self, from: data))?.metas?.items ?? []).compactMap { one in
            let kind = (one.type ?? type).lowercased()
            guard let name = one.name, !name.isEmpty, seen.insert(one.id).inserted else { return nil }
            let series = kind.contains("series") || !kind.contains("movie") && type.lowercased().contains("series")
            guard series || kind.contains("movie") || type.lowercased().contains("movie") else { return nil }
            let year = (one.releaseInfo?.text ?? one.year?.text).flatMap { Int($0.prefix(4)) }
            // Some lists count by the numbers of a site that has nothing else.
            let anime = kind.contains("anime") || type.lowercased().contains("anime") || ["kitsu:", "mal:", "anilist:", "anidb:"].contains { one.id.hasPrefix($0) }
            return ListedTitle(name: name, year: year, isSeries: series, mark: one.id, art: one.poster, isAnime: anime)
        }
    }

    /// Years come as numbers and as words.
    private struct Loose: Decodable {
        let text: String?
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            text = (try? c.decode(String.self)) ?? (try? c.decode(Int.self)).map(String.init)
        }
    }
}

/// What everyone has without setting anything up. Trakt allows its public lists in apps, also in paid ones and without signing in,
/// as long as the lists are named for what they are.
enum TraktList: String, CaseIterable, Sendable {
    case trendingMovies, trendingShows, popularMovies, popularShows, anime, watchMovies, watchShows

    var name: String {
        switch self {
        case .trendingMovies: return "Trending movies"
        case .trendingShows: return "Trending TV shows"
        case .popularMovies: return "Popular movies"
        case .popularShows: return "Popular TV shows"
        case .anime: return "Anime most watched this week"
        case .watchMovies: return "Movies on your watchlist"
        case .watchShows: return "TV shows on your watchlist"
        }
    }

    var isSeries: Bool { [.trendingShows, .popularShows, .anime, .watchShows].contains(self) }
    /// Belongs to an account.
    var isOwn: Bool { self == .watchMovies || self == .watchShows }
    var key: String { "trakt|" + rawValue }

    var path: String {
        switch self {
        case .trendingMovies: return "movies/trending"
        case .trendingShows: return "shows/trending"
        case .popularMovies: return "movies/popular"
        case .popularShows: return "shows/popular"
        case .anime: return "shows/watched/weekly"
        case .watchMovies: return "sync/watchlist/movies"
        case .watchShows: return "sync/watchlist/shows"
        }
    }

    /// Many more than a row holds, because only some of them can be played.
    var query: [(String, String)] {
        let most = [("limit", "100"), ("extended", "full,images")]
        return self == .anime ? most + [("genres", "anime")] : most
    }

    /// A list the viewer made at Trakt.
    struct Own: Decodable, Equatable, Sendable {
        struct IDs: Decodable, Equatable, Sendable { let trakt: Int }
        let name: String
        let ids: IDs
        var key: String { "trakt|list|\(ids.trakt)" }
        var path: String { "users/me/lists/\(ids.trakt)/items/movie,show" }
    }

    /// Nil when the answer isn't a list of lists.
    static func own(_ data: Data) -> [Own]? { (try? JSONDecoder().decode(LossyList<Own>.self, from: data))?.items }

    /// Some lists have the titles themselves, others wrap them. A wrapped one says itself what it is, which counts over `series`.
    static func titles(_ data: Data, series: Bool) -> [ListedTitle] {
        struct Thing: Decodable {
            struct IDs: Decodable { let trakt: Int? }
            struct Images: Decodable { let poster: LossyList<String>? }
            let title: String?
            let year: Int?
            let ids: IDs?
            let images: Images?
            let genres: LossyList<String>?
            let country: String?
        }
        struct Row: Decodable {
            let thing: Thing?
            let isSeries: Bool?
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: AnyKey.self)
                if let movie = try? c.decode(Thing.self, forKey: AnyKey("movie")) { thing = movie; isSeries = false }
                else if let show = try? c.decode(Thing.self, forKey: AnyKey("show")) { thing = show; isSeries = true }
                else { thing = try? Thing(from: decoder); isSeries = nil }
            }
        }
        var seen = Set<String>()
        return ((try? JSONDecoder().decode(LossyList<Row>.self, from: data))?.items ?? []).compactMap { row in
            let show = row.isSeries ?? series
            // A movie and a show can have the same number.
            guard let thing = row.thing, let name = thing.title, let id = thing.ids?.trakt, seen.insert("\(show) \(id)").inserted else { return nil }
            // The addresses come without a scheme.
            let art = thing.images?.poster?.items.first.map { $0.hasPrefix("http") ? $0 : "https://" + $0 }
            return ListedTitle(name: name, year: thing.year, isSeries: show, mark: "trakt:\(id)", art: art,
                               isAnime: Anime.fits(genres: thing.genres?.items ?? [], countries: [thing.country].compactMap { $0 }))
        }
    }
}

/// The rows on a genre's own page, from Trakt's public lists. They move on with what comes out and what people watch.
enum GenreRow: String, CaseIterable, Sendable {
    case fresh, trending, popular

    var name: String {
        switch self {
        case .fresh: return "New releases"
        case .trending: return "Trending now"
        case .popular: return "Popular"
        }
    }

    func path(series: Bool) -> String { (series ? "shows/" : "movies/") + (self == .trending ? "trending" : "popular") }

    /// New releases are what is popular from this year and the last.
    func query(_ genre: Genre, now: Int) -> [(String, String)] {
        let most = [("limit", "100"), ("extended", "full,images"), ("genres", genre.trakt)]
        return self == .fresh ? most + [("years", "\(now - 1)-\(now)")] : most
    }
}

extension Genre {
    /// As Trakt writes it. Several of its names can stand for one here.
    var trakt: String {
        switch self {
        case .science: return "science-fiction"
        case .sport: return "sports,sporting-event"
        case .music: return "music,musical"
        case .family: return "family,children"
        case .thriller: return "thriller,suspense"
        default: return rawValue
        }
    }
}

/// What a viewer noted at Simkl as planned to watch.
enum SimklList {
    /// When anything on the account last changed. Simkl wants this asked first, and the list only after a change.
    static func stamp(_ data: Data) -> String? {
        struct Page: Decodable { let all: String? }
        return (try? JSONDecoder().decode(Page.self, from: data)).map { $0.all ?? "" }
    }

    /// The newest first. Nil when the answer isn't such a list.
    static func titles(_ data: Data) -> [ListedTitle]? {
        struct Media: Decodable {
            struct IDs: Decodable { let simkl: Int? }
            let title: String?
            let year: Int?
            let poster: String?
            let ids: IDs?
        }
        struct One: Decodable { let added_to_watchlist_at: String?; let anime_type: String?; let movie: Media?; let show: Media? }
        struct Page: Decodable { let movies: LossyList<One>?; let shows: LossyList<One>?; let anime: LossyList<One>? }
        guard let page = try? JSONDecoder().decode(Page.self, from: data) else { return nil }
        let all = [(page.movies, false), (page.shows, false), (page.anime, true)].flatMap { list, anime in (list?.items ?? []).map { (one: $0, anime: anime) } }
        return all.sorted { ($0.one.added_to_watchlist_at ?? "") > ($1.one.added_to_watchlist_at ?? "") }.compactMap { one, anime in
            guard let media = one.movie ?? one.show, let name = media.title, let id = media.ids?.simkl else { return nil }
            let art = media.poster.map { "https://wsrv.nl/?url=https://simkl.in/posters/\($0)_m.webp&q=90" }
            return ListedTitle(name: name, year: media.year, isSeries: one.movie == nil && one.anime_type != "movie", mark: "simkl:\(id)", art: art, isAnime: anime)
        }
    }
}

/// Finds a list's titles among those that can be played, by name and year.
struct ListIndex: Sendable {
    struct Known: Sendable { let place: Int; let year: Int? }
    private var movies: [String: [Known]] = [:]
    private var shows: [String: [Known]] = [:]

    init(_ all: [(name: String, year: Int?, isSeries: Bool)]) {
        for (place, one) in all.enumerated() {
            // Providers write "EN - Heat (1995) 4K".
            let (title, year) = Watched.name(one.name), key = TitleWords.plain(title)
            guard !key.isEmpty else { continue }
            let known = Known(place: place, year: one.year ?? year)
            if one.isSeries { shows[key, default: []].append(known) } else { movies[key, default: []].append(known) }
        }
    }

    /// The same name has to be from about the same year: lists and providers can be one apart. Without a year on one side the name has to do.
    func place(of one: ListedTitle) -> Int? {
        guard let all = (one.isSeries ? shows : movies)[TitleWords.plain(one.name)] else { return nil }
        guard let year = one.year else { return all.first?.place }
        return (all.first { $0.year == year } ?? all.first { $0.year.map { abs($0 - year) == 1 } ?? false } ?? all.first { $0.year == nil })?.place
    }
}
