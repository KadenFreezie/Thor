import Foundation

struct Account: Codable, Equatable, Identifiable {
    /// Tells playlists apart. Never includes the password.
    var id: String { isList ? "m3u-\(Backup.fingerprint(server))" : "\(username)@\(server)" }
    /// A plain M3U link rather than a login. The link is then in `server`.
    var isList: Bool { username.isEmpty && password.isEmpty }
    var name: String { server == Self.demo ? "Demo" : URLComponents(string: server)?.host ?? server }

    /// Free films and a guide, for trying Thor without a provider: "demo" typed as the server. Made by demo/make.py.
    static let demo = "https://github.com/KadenFreezie/Thor/releases/download/demo/thor.m3u"

    var server: String
    var username: String
    var password: String

    /// Accepts a bare host, a full URL, or a whole M3U link
    /// (http://host:port/get.php?username=x&password=y), which fills in the login too.
    /// Any other link without a login is taken for an M3U list.
    static func parse(server rawServer: String, username: String, password: String) -> Account? {
        var raw = rawServer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        // Whatever is in the other two boxes: some people fill in all three.
        if raw.lowercased() == "demo" { return Account(server: demo, username: "", password: "") }
        if !raw.lowercased().hasPrefix("http://") && !raw.lowercased().hasPrefix("https://") {
            raw = "http://" + raw
        }
        guard var parts = URLComponents(string: raw), let host = parts.host, !host.isEmpty else { return nil }

        var user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        var pass = password.trimmingCharacters(in: .whitespacesAndNewlines)
        for item in parts.queryItems ?? [] {
            if item.name == "username", user.isEmpty { user = item.value ?? "" }
            if item.name == "password", pass.isEmpty { pass = item.value ?? "" }
        }
        if user.isEmpty, pass.isEmpty, parts.path.count > 1 || parts.query != nil {
            return parts.string.map { Account(server: $0, username: "", password: "") }
        }
        guard !user.isEmpty, !pass.isEmpty else { return nil }

        parts.query = nil
        parts.fragment = nil
        parts.scheme = parts.scheme?.lowercased()
        var path = parts.path
        if path.hasSuffix(".php"), let slash = path.lastIndex(of: "/") { path = String(path[..<slash]) }
        while path.hasSuffix("/") { path.removeLast() }
        parts.path = path
        guard let server = parts.string else { return nil }
        return Account(server: server, username: user, password: pass)
    }
}

struct AccountInfo: Decodable, Equatable {
    let authorized: Bool
    let status: String
    let message: String?
    let expires: Date?
    let maxConnections: Int?
    let activeConnections: Int?
    /// The server's own clock, which its archive goes by.
    let zone: TimeZone?

    init(status: String) {
        authorized = true
        self.status = status
        message = nil
        expires = nil
        maxConnections = nil
        activeConnections = nil
        zone = nil
    }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: AnyKey.self)
        guard let user = root.object("user_info") else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No user_info"))
        }
        authorized = (user.int("auth") ?? 0) == 1
        status = user.string("status") ?? (authorized ? "Active" : "Unknown")
        message = user.string("message")
        expires = user.int("exp_date").map { Date(timeIntervalSince1970: TimeInterval($0)) }
        maxConnections = user.int("max_connections")
        activeConnections = user.int("active_cons")
        zone = root.object("server_info").flatMap { Self.zone(named: $0.string("timezone"), at: $0.int("timestamp_now"), saying: $0.string("time_now")) }
    }

    /// Many servers name a time zone they don't keep to, so the time they say it is counts for more.
    static func zone(named name: String?, at stamp: Int?, saying words: String?) -> TimeZone? {
        let named = name.flatMap { TimeZone(identifier: $0) }
        let reader = DateFormatter()
        reader.locale = Locale(identifier: "en_US_POSIX")
        reader.timeZone = TimeZone(secondsFromGMT: 0)
        reader.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let stamp, let said = words.flatMap({ reader.date(from: $0) }) else { return named }
        // To the quarter of an hour, which is as fine as time zones get.
        let off = Int(((said.timeIntervalSince1970 - Double(stamp)) / 900).rounded()) * 900
        guard abs(off) <= 14 * 3600 else { return named }
        // The name also knows about summer time.
        if let named, named.secondsFromGMT(for: Date(timeIntervalSince1970: Double(stamp))) == off { return named }
        return TimeZone(secondsFromGMT: off)
    }
}

enum Catalogue: String, Codable, CaseIterable {
    case live, movies, series
}

struct Category: Decodable, Identifiable, Hashable {
    let id: String
    let name: String

    init(id: String, name: String) { self.id = id; self.name = name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.string("category_id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No category_id"))
        }
        self.id = id
        name = c.string("category_name") ?? "Category \(id)"
    }
}

/// Anything the player can open. Also what favourites, recents and resume points store.
struct Playable: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case live, movie, episode, series }

    let kind: Kind
    let streamID: Int
    var title: String
    var subtitle: String?
    var art: String?
    var fileExtension: String
    var rating: String?
    /// The channel's name in guide files.
    var guideID: String?
    /// The provider's category.
    var group: String?
    /// All its categories, where the provider lists a channel in several.
    var also: [String]?
    /// The mark of the playlist it comes from. Nil for the main one.
    var source: String?
    /// The address, for things from an M3U list. May hold a login, so it stays out of backups.
    var link: String?
    /// The show's number at The Movie Database and its year, for episodes. Films are looked up when they are needed.
    var tmdb: Int?
    var year: Int?
    /// The show an episode belongs to, for finding the next one.
    var series: Int?
    /// What it is about and when the provider added it, for sorting and filtering.
    var genre: String?
    var added: Int?
    /// For how many days the provider keeps what was on a channel. Nil for those it doesn't.
    var archive: Int?
    /// How an M3U list says to ask for that. May hold a login, like the link.
    var catchup: String?
    /// A show from that archive, rather than the channel itself.
    var past: Past?
    /// What a Jellyfin server calls it, and the show it belongs to. Nil for everything from a provider.
    var remote: String?
    var show: String?

    var id: String {
        (past.map { "past-\(streamID)-\(Int($0.start.timeIntervalSince1970))" } ?? "\(kind.rawValue)-\(streamID)") + (source.map { "@\($0)" } ?? "")
    }
    var isLive: Bool { kind == .live }
}

struct LiveRow: Decodable {
    var playable: Playable
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.int("stream_id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No stream_id"))
        }
        playable = Playable(kind: .live, streamID: id, title: c.string("name") ?? "Channel \(id)",
                            subtitle: nil, art: c.string("stream_icon"), fileExtension: "ts", rating: nil,
                            guideID: c.string("epg_channel_id"), group: c.string("category_id"),
                            archive: c.int("tv_archive") == 1 ? max(1, c.int("tv_archive_duration") ?? 1) : nil)
        let ids = AnyKey("category_ids")
        let all = (try? c.decode([Int].self, forKey: ids))?.map(String.init) ?? (try? c.decode([String].self, forKey: ids)) ?? []
        if all.count > 1 { playable.also = all }
    }
}

struct MovieRow: Decodable {
    let playable: Playable
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.int("stream_id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No stream_id"))
        }
        playable = Playable(kind: .movie, streamID: id, title: c.string("name", "title") ?? "Movie \(id)",
                            subtitle: nil, art: c.string("stream_icon", "cover"),
                            fileExtension: c.string("container_extension") ?? "mp4",
                            rating: c.string("rating").flatMap { Double($0) ?? 0 > 0 ? $0 : nil }, group: c.string("category_id"),
                            year: c.contains(AnyKey("year")) ? c.int("year").flatMap { $0 > 1870 ? $0 : nil } : nil,
                            // Most providers leave it out, and asking tens of thousands of times for what isn't there takes a while.
                            genre: c.contains(AnyKey("genre")) ? c.string("genre") : nil, added: c.int("added"))
    }
}

struct Series: Decodable, Identifiable, Hashable {
    let id: Int
    let title: String
    let art: String?
    let plot: String?
    let rating: String?

    let group: String?
    /// The mark of the playlist it comes from. Nil for the main one.
    let source: String?
    var genre: String?
    var year: Int?
    /// When it last got a new episode.
    var added: Int?
    /// What a Jellyfin server calls it.
    var remote: String?

    init(id: Int, title: String, art: String?, plot: String? = nil, rating: String? = nil, group: String? = nil, source: String? = nil) {
        self.group = group
        self.source = source
        self.id = id
        self.title = title
        self.art = art
        self.plot = plot
        self.rating = rating
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.int("series_id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No series_id"))
        }
        self.id = id
        title = c.string("name", "title") ?? "Series \(id)"
        art = c.string("cover", "stream_icon")
        plot = c.string("plot")
        group = c.string("category_id")
        source = nil
        rating = c.string("rating").flatMap { Double($0) ?? 0 > 0 ? $0 : nil }
        genre = c.string("genre")
        year = c.string("releaseDate", "release_date", "releasedate", "year").flatMap { Int($0.prefix(4)) }.flatMap { $0 > 1870 ? $0 : nil }
        added = c.int("last_modified", "added")
    }
}

/// A movie or show as it is kept on disk. Series reads what providers send, so it can't be saved as it is.
struct KeptTitle: Codable, Equatable, Sendable {
    var movie: Playable?
    var id: Int?
    var title: String?
    var art, plot, rating, group, source, genre: String?
    var year, added: Int?

    init(_ movie: Playable) { self.movie = movie }

    init(_ s: Series) {
        id = s.id; title = s.title; art = s.art; plot = s.plot; rating = s.rating
        group = s.group; source = s.source; genre = s.genre; year = s.year; added = s.added
    }

    /// Nil where this is a movie.
    var series: Series? {
        guard movie == nil, let id, let title else { return nil }
        var s = Series(id: id, title: title, art: art, plot: plot, rating: rating, group: group, source: source)
        s.genre = genre; s.year = year; s.added = added
        return s
    }
}

struct MovieDetail: Decodable {
    let plot: String?
    let genre: String?
    let cast: String?
    let duration: String?
    let released: String?
    let backdrop: String?
    /// Its number at The Movie Database.
    let tmdb: Int?
    var director: String?
    var country: String?
    var age: String?
    /// "4K", "HDR", "5.1", where the provider has looked into the file.
    var badges: [String] = []
    /// Its number at YouTube.
    var trailer: String?

    init() { plot = nil; genre = nil; cast = nil; duration = nil; released = nil; backdrop = nil; tmdb = nil }

    init(from decoder: Decoder) throws {
        let info = try decoder.container(keyedBy: AnyKey.self).object("info")
        plot = info?.string("plot", "description")
        genre = info?.string("genre")
        cast = info?.string("cast", "actors")
        duration = info?.string("duration")
        released = info?.string("releasedate", "release_date")
        backdrop = info?.string("backdrop_path", "cover_big", "movie_image")
        tmdb = info?.int("tmdb_id", "tmdb").flatMap { $0 > 0 ? $0 : nil }
        director = info?.string("director")
        country = info?.string("country")
        trailer = Trailer.youTube(info?.string("youtube_trailer", "trailer"))
        age = info?.string("mpaa_rating", "age").flatMap { ["0", "n/a", "nr"].contains($0.lowercased()) ? nil : $0 }
        let video = info?.object("video"), audio = info?.object("audio")
        badges = FileBadges.of(width: video?.int("width"), height: video?.int("height"), transfer: video?.string("color_transfer"), channels: audio?.int("channels"))
    }
}

struct Episode: Decodable, Identifiable, Hashable {
    let id: Int
    let number: Int
    let season: Int
    let title: String
    let plot: String?
    let duration: String?
    let art: String?
    let fileExtension: String
    var released: String?
    var rating: String?
    /// What a Jellyfin server calls it, and whether it says that this one was watched.
    var remote: String?
    var played = false

    init(id: Int, number: Int, season: Int, title: String, plot: String?, duration: String?, art: String?, fileExtension: String,
         released: String? = nil, rating: String? = nil, remote: String? = nil, played: Bool = false) {
        self.id = id
        self.number = number
        self.season = season
        self.title = title
        self.plot = plot
        self.duration = duration
        self.art = art
        self.fileExtension = fileExtension
        self.released = released
        self.rating = rating
        self.remote = remote
        self.played = played
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.int("id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No episode id"))
        }
        let info = c.object("info")
        self.id = id
        number = c.int("episode_num") ?? 0
        season = c.int("season") ?? info?.int("season") ?? 1
        title = c.string("title") ?? "Episode \(number)"
        plot = info?.string("plot", "overview")
        duration = info?.string("duration")
        art = info?.string("movie_image", "cover_big")
        released = info?.string("release_date", "releasedate", "air_date")
        rating = info?.string("rating").flatMap { Double($0) ?? 0 > 0 ? $0 : nil }
        fileExtension = c.string("container_extension") ?? "mp4"
    }

    func playable(of series: Series, tmdb: Int? = nil, year: Int? = nil) -> Playable {
        Playable(kind: .episode, streamID: id, title: series.title,
                 subtitle: "S\(season) E\(number) · \(title)", art: series.art ?? art,
                 fileExtension: fileExtension, rating: nil, source: series.source, tmdb: tmdb, year: year, series: series.id, remote: remote, show: series.remote)
    }
}

struct Season: Identifiable, Hashable {
    let number: Int
    let episodes: [Episode]
    var id: Int { number }
}

struct SeriesDetail: Decodable {
    let plot: String?
    let genre: String?
    let cast: String?
    let backdrop: String?
    let released: String?
    /// The show's number at The Movie Database.
    let tmdb: Int?
    let seasons: [Season]
    var director: String?
    /// Minutes an episode usually lasts.
    var minutes: Int?
    /// Its number at YouTube.
    var trailer: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let info = c.object("info")
        plot = info?.string("plot")
        genre = info?.string("genre")
        cast = info?.string("cast")
        backdrop = info?.string("backdrop_path", "cover")
        released = info?.string("releaseDate", "releasedate", "release_date")
        tmdb = info?.int("tmdb", "tmdb_id").flatMap { $0 > 0 ? $0 : nil }
        director = info?.string("director")
        trailer = Trailer.youTube(info?.string("youtube_trailer", "trailer"))
        minutes = info?.int("episode_run_time").flatMap { $0 > 0 ? $0 : nil }
        // Either {"1": [...], "2": [...]} or [[...], [...]].
        let groups = (try? c.decode(LossyList<LossyList<Episode>>.self, forKey: AnyKey("episodes")))?.items ?? []
        seasons = Dictionary(grouping: groups.flatMap(\.items), by: \.season)
            .map { Season(number: $0.key, episodes: $0.value.sorted { $0.number < $1.number }) }
            .sorted { $0.number < $1.number }
    }
}

struct Programme: Decodable, Identifiable, Hashable {
    let title: String
    let summary: String?
    let start: Date
    let end: Date
    var id: Date { start }

    /// "LIVE" or "NEW", which some guides write behind the title in tiny raised letters.
    let tag: String?
    /// The part of it worth showing: that something is live goes without saying here.
    var badge: String? { tag == "LIVE" ? nil : tag }

    init(title: String, summary: String?, start: Date, end: Date, tag: String? = nil) {
        let parts = tag == nil ? Self.untag(title) : (title, tag)
        self.title = parts.0
        self.tag = parts.1
        self.summary = summary
        self.start = start
        self.end = end
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let s = c.int("start_timestamp"), let e = c.int("stop_timestamp", "end_timestamp"), e > s else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No programme times"))
        }
        start = Date(timeIntervalSince1970: TimeInterval(s))
        end = Date(timeIntervalSince1970: TimeInterval(e))
        (title, tag) = Self.untag(Self.text(c.string("title")) ?? "No information")
        summary = Self.text(c.string("description"))
    }

    static func untag(_ title: String) -> (String, String?) {
        // Only decorated letters count: a show can really be called "New".
        guard let last = title.unicodeScalars.last, last.value > 127,
              let cut = title.lastIndex(where: \.isWhitespace), cut > title.startIndex else { return (title, nil) }
        let word = title[title.index(after: cut)...]
        guard word.unicodeScalars.allSatisfy({ $0.value > 127 }) else { return (title, nil) }
        // The raised small capitals come out as phonetic letters.
        let plain = GuideFile.plain(String(word)).replacingOccurrences(of: "\u{26A}", with: "i").replacingOccurrences(of: "\u{274}", with: "n")
        guard ["live", "new"].contains(plain) else { return (title, nil) }
        return (title[..<cut].trimmingCharacters(in: .whitespaces), plain.uppercased())
    }

    /// Titles are normally base64, but some panels send plain text.
    static func text(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        guard raw.count % 4 == 0, let data = Data(base64Encoded: raw),
              let decoded = String(data: data, encoding: .utf8),
              !decoded.unicodeScalars.contains(where: { $0.value < 9 }) else { return raw }
        let trimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func shifted(hours: Int) -> Programme {
        guard hours != 0 else { return self }
        let by = TimeInterval(hours * 3600)
        return Programme(title: title, summary: summary, start: start.addingTimeInterval(by), end: end.addingTimeInterval(by), tag: tag)
    }

    /// In order, one programme per start time, with overlaps trimmed.
    static func tidy(_ list: [Programme]) -> [Programme] {
        var out: [Programme] = []
        for p in list.sorted(by: { $0.start < $1.start }) {
            if let last = out.last {
                if last.start == p.start { continue }
                if last.end > p.start {
                    out[out.count - 1] = Programme(title: last.title, summary: last.summary, start: last.start, end: p.start, tag: last.tag)
                }
            }
            out.append(p)
        }
        return out
    }

    func isOn(at date: Date) -> Bool { start <= date && date < end }

    func progress(at date: Date) -> Double {
        min(1, max(0, date.timeIntervalSince(start) / end.timeIntervalSince(start)))
    }
}

struct EPGResponse: Decodable {
    let programmes: [Programme]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let list = (try? c.decode(LossyList<Programme>.self, forKey: AnyKey("epg_listings")))?.items ?? []
        programmes = Programme.tidy(list)
    }
}
