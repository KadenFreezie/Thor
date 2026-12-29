import Foundation

/// Names as they are searched: without accents, apostrophes and signs. "Scooby-Doo!" is found with "scooby doo", however it was typed or said.
enum TitleWords {
    static func plain(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0 != "'" && $0 != "’" }
        return folded.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    static func of(_ query: String) -> [String] { plain(query).split(separator: " ").map(String.init) }
}

/// What a file is, from what the provider measured: "4K", "HDR", "5.1".
enum FileBadges {
    static func of(width: Int?, height: Int?, transfer: String?, channels: Int?) -> [String] {
        var out: [String] = []
        // By the width too: a wide film in 4K has far fewer lines than 2160.
        let wide = width ?? 0, high = height ?? 0
        if wide >= 3200 || high >= 2000 { out.append("4K") } else if wide >= 1800 || high >= 1000 { out.append("1080p") } else if wide >= 1200 || high >= 700 { out.append("720p") }
        switch transfer?.lowercased() {
        case "smpte2084"?: out.append("HDR")
        case "arib-std-b67"?: out.append("HLG")
        default: break
        }
        if let channels, channels >= 6 { out.append(channels >= 8 ? "7.1" : "5.1") }
        return out
    }
}

/// Someone in front of the camera.
struct CastMember: Equatable, Hashable, Identifiable, Sendable {
    let name: String
    var role: String?
    var photo: String?
    var id: String { name }

    /// Providers send them as one line: "Anna Low, Ben Marsh, Cara Holt".
    static func list(_ line: String?) -> [CastMember] {
        var seen = Set<String>()
        return (line ?? "").split { $0 == "," || $0 == ";" || $0 == "|" }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.lowercased() != "n/a" && seen.insert($0).inserted }.prefix(20).map { CastMember(name: $0) }
    }

    /// For the ones without a photo.
    var initials: String { let parts = name.split(separator: " "); return [parts.first, parts.count > 1 ? parts.last : nil].compactMap { $0?.first }.map(String.init).joined().uppercased() }
}

/// What The Movie Database knows about a movie or show beyond what the provider sends.
struct TitleExtra: Equatable, Sendable {
    var tmdb: Int?
    var tagline: String?
    var plot: String?
    var genres: [String] = []
    var minutes: Int?
    /// "PG-13" or "TV-14".
    var age: String?
    var score: Double?
    var status: String?
    var directors: [String] = []
    var writers: [String] = []
    /// Where a show ran.
    var network: String?
    var countries: [String] = []
    var cast: [CastMember] = []
    /// The name as it is drawn on the poster, on a clear background.
    var logo: String?
    var backdrop: String?
}

/// The Movie Database. Its key comes from the build, see store/APP_STORE.md. Without one, Thor shows what the provider sends.
enum MovieDatabase {
    private static let built: String? = (Bundle.main.object(forInfoDictionaryKey: "ThorTMDB") as? String)
        .map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty || $0.hasPrefix("$") ? nil : $0 }
    private static let lock = NSLock()
    private static var typed: String?
    /// The viewer's own key. It counts for more than the one from the build.
    static var own: String? {
        get { lock.lock(); defer { lock.unlock() }; return typed }
        set { lock.lock(); defer { lock.unlock() }; typed = newValue }
    }
    static var key: String? { own ?? built }
    static var isOn: Bool { key != nil }

    /// There are two kinds of key: a short one that goes into the address, and a long one that is sent along.
    static func isLong(_ key: String) -> Bool { key.count > 60 }

    static func request(_ url: URL, key: String) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 10)
        if isLong(key) { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return request
    }

    /// Answers 200 to a key that works and 401 to one that doesn't.
    static func check(_ key: String) -> URLRequest? { address("authentication", [], key).map { request($0, key: key) } }
    /// The words it asks for wherever its information is used.
    static let notice = "This product uses the TMDB API but is not endorsed or certified by TMDB."

    static func about(_ id: Int, series: Bool, key: String) -> URL? {
        address(series ? "tv/\(id)" : "movie/\(id)", [("append_to_response", series ? "aggregate_credits,content_ratings,images" : "credits,release_dates,images"),
                                                      ("include_image_language", "en,null")], key)
    }

    static func search(_ title: String, year: Int?, series: Bool, key: String) -> URL? {
        address(series ? "search/tv" : "search/movie", [("query", title)] + (year.map { [(series ? "first_air_date_year" : "year", String($0))] } ?? []), key)
    }

    private static func address(_ path: String, _ query: [(String, String)], _ key: String) -> URL? {
        var parts = URLComponents(string: "https://api.themoviedb.org/3/" + path)
        let all = (isLong(key) ? [] : [("api_key", key)]) + query
        if !all.isEmpty { parts?.queryItems = all.map { URLQueryItem(name: $0.0, value: $0.1) } }
        return parts?.url
    }

    /// The one that was searched for. Only the same name counts: another film's cast would be worse than none.
    static func pick(_ data: Data, title: String, year: Int?) -> Int? {
        guard let page = try? JSONDecoder().decode(Found.self, from: data) else { return nil }
        let wanted = TitleWords.plain(title)
        let same = page.results.items.filter { one in [one.title, one.name, one.original_title, one.original_name].compactMap { $0 }.contains { TitleWords.plain($0) == wanted } }
        // Two films with one name, and no year to tell them apart.
        guard let first = same.first, year != nil || same.count == 1 else { return nil }
        return first.id
    }

    static func read(_ data: Data) -> TitleExtra? {
        guard let page = try? JSONDecoder().decode(Page.self, from: data) else { return nil }
        func text(_ value: String?) -> String? { value.flatMap { $0.isEmpty ? nil : $0 } }
        func picture(_ path: String?, _ size: String) -> String? { text(path).map { "https://image.tmdb.org/t/p/\(size)\($0)" } }
        var out = TitleExtra(tmdb: page.id)
        out.tagline = text(page.tagline)
        out.plot = text(page.overview)
        out.genres = page.genres?.items.map(\.name) ?? []
        out.minutes = (page.runtime ?? page.episode_run_time?.first).flatMap { $0 > 0 ? $0 : nil }
        // A handful of votes says nothing.
        out.score = (page.vote_count ?? 0) >= 10 ? page.vote_average : nil
        out.status = text(page.status)
        out.network = page.networks?.items.first?.name
        out.countries = page.production_countries?.items.map(\.name) ?? []
        let crew = page.credits?.crew?.items ?? []
        func names(_ jobs: Set<String>) -> [String] {
            var seen = Set<String>()
            return crew.filter { jobs.contains($0.job ?? "") && seen.insert($0.name).inserted }.prefix(3).map(\.name)
        }
        out.directors = page.created_by?.items.isEmpty == false ? page.created_by!.items.prefix(3).map(\.name) : names(["Director"])
        out.writers = names(["Screenplay", "Writer", "Story"])
        var seen = Set<String>()
        out.cast = (page.credits?.cast ?? page.aggregate_credits?.cast)?.items.filter { seen.insert($0.name).inserted }.prefix(20)
            .map { CastMember(name: $0.name, role: text($0.character ?? $0.roles?.items.first?.character), photo: picture($0.profile_path, "w342")) } ?? []
        // tvOS can't draw the ones that come as SVG.
        out.logo = picture(page.images?.logos?.items.first { $0.file_path.lowercased().hasSuffix(".png") }?.file_path, "w500")
        out.backdrop = picture(page.backdrop_path, "w1280")
        out.age = text(page.content_ratings?.results.items.first { $0.iso_3166_1 == "US" }?.rating)
            ?? page.release_dates?.results.items.first { $0.iso_3166_1 == "US" }?.release_dates?.items.compactMap { text($0.certification) }.first
        return out
    }

    // MARK: Its answers

    private struct Found: Decodable {
        struct One: Decodable { let id: Int; let title, name, original_title, original_name: String? }
        let results: LossyList<One>
    }

    private struct Page: Decodable {
        struct Named: Decodable { let name: String }
        struct Role: Decodable { let character: String? }
        struct Person: Decodable { let name: String; let character, job, profile_path: String?; let roles: LossyList<Role>? }
        struct Credits: Decodable { let cast, crew: LossyList<Person>? }
        struct Picture: Decodable { let file_path: String }
        struct Pictures: Decodable { let logos: LossyList<Picture>? }
        struct Release: Decodable { let certification: String? }
        struct Rating: Decodable { let iso_3166_1: String; let rating: String?; let release_dates: LossyList<Release>? }
        struct Ratings: Decodable { let results: LossyList<Rating> }
        let id: Int
        let tagline, overview, status, backdrop_path: String?
        let genres, networks, production_countries, created_by: LossyList<Named>?
        let runtime: Int?
        let episode_run_time: [Int]?
        let vote_average: Double?
        let vote_count: Int?
        let credits, aggregate_credits: Credits?
        let images: Pictures?
        let content_ratings, release_dates: Ratings?
    }
}

/// Titles of the same kind from the same playlist, for the bottom of a title's page.
enum TitleKin {
    /// Their places in the list, the closest first.
    static func places(of id: String, in all: [TitleFacts], limit: Int = 20) -> [Int] {
        guard let me = all.first(where: { $0.id == id }), !me.genres.isEmpty else { return [] }
        let mine = Set(me.genres)
        var hits: [(score: Double, place: Int)] = []
        for (i, one) in all.enumerated() where one.isSeries == me.isSeries && one.key != me.key {
            let shared = one.genres.filter(mine.contains).count
            guard shared > 0 else { continue }
            // Many of the same genres and few others, then what is well rated and about as old.
            var score = Double(shared) / Double(mine.count + one.genres.count - shared) * 10 + one.rating / 2
            if let a = one.year, let b = me.year { score -= min(3, Double(abs(a - b)) / 10) }
            hits.append((score, i))
        }
        var names = Set<String>(), out: [Int] = []
        for hit in hits.sorted(by: { ($0.score, -$0.place) > ($1.score, -$1.place) }) where names.insert(all[hit.place].key).inserted {
            out.append(hit.place)
            if out.count == limit { break }
        }
        return out
    }
}
