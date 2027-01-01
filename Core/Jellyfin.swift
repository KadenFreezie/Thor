import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// A Jellyfin server, for people who have one: its movies and shows then take the place of the provider's.
// Written against the API of Jellyfin 10.9 and later. Other programs answer the same requests with catalogs in place of files. Those say so
// in their public info, have no end to page to, and don't convert anything.

/// Who is signed in, and where. Holds a key, so it lives in the keychain and nowhere else.
struct JellyfinLogin: Codable, Equatable {
    /// Without a slash at the end. It can have a path, and that path can be a secret of its own.
    var server: String
    var serverID: String
    var serverName: String
    var userID: String
    var userName: String
    var token: String
    /// Made of catalogs rather than of files.
    var catalogs: Bool

    /// Tells its titles apart from every playlist's. Gives neither the address nor the user away.
    var mark: String { "~j" + String(Backup.fingerprint(serverID + "|" + userID).suffix(8)) }
}

/// A server that answered, before anyone has signed in.
struct JellyfinServer: Equatable {
    let address: String
    let id: String
    let name: String
    let version: String
    let catalogs: Bool

    static func read(_ data: Data, address: String) -> JellyfinServer? {
        guard let page = try? JSONDecoder().decode(JellyfinObject.self, from: data).fields, let id = page.string("Id"), let version = page.string("Version") else { return nil }
        return JellyfinServer(address: address, id: id, name: page.string("ServerName") ?? "Jellyfin", version: version, catalogs: page.object("aiostreams") != nil)
    }

    /// What to try for what was typed, the likeliest first. At home nobody has a certificate, elsewhere nearly everybody does.
    static func addresses(_ typed: String) -> [String] {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        // Copied out of a browser.
        for end in ["/web/index.html", "/web/", "/web"] {
            if let cut = text.range(of: end), text[cut.upperBound...].isEmpty || text[cut.upperBound...].hasPrefix("#") { text = String(text[..<cut.lowerBound]) }
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard !text.isEmpty else { return [] }
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return URLComponents(string: text)?.host.map { $0.isEmpty ? [] : [text] } ?? [] }
        guard let parts = URLComponents(string: "http://" + text), let host = parts.host, !host.isEmpty else { return [] }
        let home = host.hasSuffix(".local") || !host.contains(".") || host.split(separator: ".").allSatisfy { Int($0) != nil }
        var out = home ? ["http://" + text, "https://" + text] : ["https://" + text, "http://" + text]
        if parts.port == nil {
            var usual = parts
            usual.port = 8096
            if let one = usual.string { out.append(one) }
        }
        return out
    }
}

/// The names on a server's sign-in screen.
struct JellyfinPerson: Equatable, Identifiable {
    let id: String
    let name: String
    let hasPassword: Bool

    static func list(_ data: Data) -> [JellyfinPerson] {
        (try? JSONDecoder().decode(LossyList<JellyfinObject>.self, from: data))?.items.compactMap { one in
            guard let id = one.fields.string("Id"), let name = one.fields.string("Name") else { return nil }
            return JellyfinPerson(id: id, name: name, hasPassword: one.fields.flag("HasPassword") ?? true)
        } ?? []
    }
}

struct JellyfinObject: Decodable {
    let fields: KeyedDecodingContainer<AnyKey>
    init(from decoder: Decoder) throws { fields = try decoder.container(keyedBy: AnyKey.self) }
}

extension KeyedDecodingContainer where Key == AnyKey {
    func flag(_ name: String) -> Bool? { try? decode(Bool.self, forKey: AnyKey(name)) }
    func number(_ name: String) -> Double? { try? decode(Double.self, forKey: AnyKey(name)) }
    func strings(_ name: String) -> [String] { (try? decode(LossyList<String>.self, forKey: AnyKey(name)))?.items ?? [] }
    func objects(_ name: String) -> [KeyedDecodingContainer<AnyKey>] { (try? decode(LossyList<JellyfinObject>.self, forKey: AnyKey(name)))?.items.map(\.fields) ?? [] }
}

/// Pictures are noted down as "jellyfin:item/Primary?tag=x", so that the server's address is in no favorite, backup or synced list.
enum JellyfinArt {
    static let scheme = "jellyfin:"
    private static let lock = NSLock()
    private static var server: String?

    static func use(_ address: String?) { lock.lock(); defer { lock.unlock() }; server = address }

    static func note(_ item: String, _ kind: String, _ tag: String?) -> String? { tag.map { "\(scheme)\(item)/\(kind)?tag=\($0)" } }

    /// The real address. Everything else stays as it is, and one from a server that isn't in use has none.
    static func address(_ url: String, width: Int) -> String? {
        guard url.hasPrefix(scheme) else { return url }
        lock.lock(); defer { lock.unlock() }
        guard let server else { return nil }
        let parts = url.dropFirst(scheme.count).split(separator: "/", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        let words = parts[1].split(separator: "?", maxSplits: 1)
        guard let kind = words.first else { return nil }
        return "\(server)/Items/\(parts[0])/Images/\(kind)?maxWidth=\(width)&quality=90" + (words.count == 2 ? "&\(words[1])" : "")
    }
}

/// A movie, show, season or episode as the server describes it.
struct JellyfinItem: Decodable, Equatable {
    let id: String
    let type: String
    let name: String
    let overview: String?
    let year: Int?
    let premiere: String?
    /// Seconds since 1970.
    let added: Int?
    let genres: [String]
    let rating: Double?
    let age: String?
    let seconds: Int?
    let status: String?
    let tagline: String?
    let studio: String?
    let countries: [String]
    let tmdb: Int?
    let imdb: String?
    let isAnime: Bool
    let people: [Person]
    let poster: String?
    let backdrop: String?
    let logo: String?
    let badges: [String]
    let trailer: String?
    /// Not there: an episode that hasn't been shown yet, or is missing.
    let isMissing: Bool
    // Episodes.
    let number: Int?
    let season: Int?
    let seriesID: String?
    let seriesName: String?
    let seriesPoster: String?
    // What this user has done with it.
    let position: Int
    let played: Bool
    let favorite: Bool
    // Libraries.
    let collection: String?
    let needsGenre: Bool

    struct Person: Equatable { let name: String; let role: String?; let type: String; let photo: String? }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.string("Id") else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No Id")) }
        self.id = id
        type = c.string("Type") ?? ""
        name = c.string("Name") ?? "Untitled"
        overview = c.string("Overview").map(Self.plain)
        premiere = c.string("PremiereDate").map { String($0.prefix(10)) }
        year = c.int("ProductionYear") ?? premiere.flatMap { Int($0.prefix(4)) }
        added = c.string("DateCreated").flatMap(Self.stamp)
        genres = c.strings("Genres")
        rating = c.number("CommunityRating").flatMap { $0 > 0 ? $0 : nil }
        age = c.string("OfficialRating")
        seconds = Self.seconds(c.int("RunTimeTicks")).flatMap { $0 > 0 ? $0 : nil }
        status = c.string("Status")
        tagline = c.strings("Taglines").first { !$0.isEmpty }
        studio = c.objects("Studios").first?.string("Name")
        countries = c.strings("ProductionLocations")
        tmdb = c.object("ProviderIds")?.int("Tmdb").flatMap { $0 > 0 ? $0 : nil }
        imdb = c.object("ProviderIds")?.string("Imdb")
        let sites = ["Kitsu", "MyAnimeList", "AniList", "AniDB"], numbers = c.object("ProviderIds")
        isAnime = sites.contains { numbers?.string($0) != nil } || Anime.fits(genres: c.strings("Genres"), countries: c.strings("ProductionLocations"))
        people = c.objects("People").compactMap { one in
            guard let name = one.string("Name") else { return nil }
            return Person(name: name, role: one.string("Role"), type: one.string("Type") ?? "", photo: one.string("Id").flatMap { JellyfinArt.note($0, "Primary", one.string("PrimaryImageTag")) })
        }
        let tags = c.object("ImageTags")
        poster = JellyfinArt.note(id, "Primary", tags?.string("Primary"))
        let own = JellyfinArt.note(id, "Backdrop", c.strings("BackdropImageTags").first)
        backdrop = own ?? c.string("ParentBackdropItemId").flatMap { JellyfinArt.note($0, "Backdrop", c.strings("ParentBackdropImageTags").first) }
        logo = JellyfinArt.note(id, "Logo", tags?.string("Logo")) ?? c.string("ParentLogoItemId").flatMap { JellyfinArt.note($0, "Logo", c.string("ParentLogoImageTag")) }
        isMissing = c.string("LocationType") == "Virtual"
        number = c.int("IndexNumber")
        season = c.int("ParentIndexNumber")
        let show = c.string("SeriesId")
        seriesID = show
        seriesName = c.string("SeriesName")
        seriesPoster = show.flatMap { JellyfinArt.note($0, "Primary", c.string("SeriesPrimaryImageTag")) }
        let user = c.object("UserData")
        position = Self.seconds(user?.int("PlaybackPositionTicks")) ?? 0
        played = user?.flag("Played") ?? false
        favorite = user?.flag("IsFavorite") ?? false
        collection = c.string("CollectionType")
        needsGenre = c.object("aiostreams")?.flag("genreRequired") ?? false
        let streams = c.objects("MediaSources").first?.objects("MediaStreams") ?? c.objects("MediaStreams")
        badges = JellyfinSource.badges(streams)
        trailer = c.objects("RemoteTrailers").lazy.compactMap { Trailer.youTube($0.string("Url")) }.first
    }

    /// Jellyfin counts in ten millionths of a second.
    static func seconds(_ ticks: Int?) -> Int? { ticks.map { max(0, $0) / 10_000_000 } }

    /// "2019-11-04T03:08:41.0000000Z" as seconds since 1970. By hand: a formatter takes far too long for ten thousand titles.
    static func stamp(_ text: String) -> Int? {
        let parts = text.prefix(19).split { !$0.isNumber }.compactMap { Int($0) }
        guard parts.count >= 3, parts[0] > 1970, (1...12).contains(parts[1]) else { return nil }
        // Counted in years that begin in March, so that the leap day comes last.
        let year = parts[1] > 2 ? parts[0] : parts[0] - 1, month = (parts[1] + 9) % 12
        let days = 365 * year + year / 4 - year / 100 + year / 400 + (153 * month + 2) / 5 + parts[2] - 1 - 719_468
        return days * 86_400 + (parts.count >= 6 ? parts[3] * 3600 + parts[4] * 60 + parts[5] : 0)
    }

    /// Some descriptions come with the marks of a web page.
    private static func plain(_ text: String) -> String {
        guard text.contains("<") else { return text }
        return text.replacingOccurrences(of: "<br[^>]*>", with: "\n", options: .regularExpression).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }
}

/// The items of an answer and how many there are in all.
struct JellyfinPage: Decodable {
    let items: [JellyfinItem]
    let total: Int

    init(from decoder: Decoder) throws {
        // Most answers are {"Items": [...]}, a few are just the list.
        if let c = try? decoder.container(keyedBy: AnyKey.self), c.contains(AnyKey("Items")) {
            items = try c.decode(LossyList<JellyfinItem>.self, forKey: AnyKey("Items")).items
            total = c.int("TotalRecordCount") ?? items.count
        } else {
            items = try LossyList<JellyfinItem>(from: decoder).items
            total = items.count
        }
    }
}

// MARK: As Thor knows them

extension JellyfinItem {
    /// Thor counts titles by number, Jellyfin by a long name. Always the same one for the same name, and small enough for any number format.
    static func number(_ id: String) -> Int {
        let plain = id.lowercased().filter { $0 != "-" }
        return Int((UInt64(Backup.fingerprint(plain), radix: 16) ?? 0) & 0x1F_FFFF_FFFF_FFFF)
    }

    var score: String? { rating.map { String(format: "%.1f", $0) } }

    /// A movie, or an episode for "Continue watching". Nil for anything that can't be played.
    func playable(_ mark: String, group: String? = nil) -> Playable? {
        switch type {
        case "Movie", "Video":
            return Playable(kind: .movie, streamID: Self.number(id), title: name, art: poster, fileExtension: "", rating: score, group: group, source: mark, tmdb: tmdb,
                            year: year, genre: genres.isEmpty ? nil : genres.joined(separator: ", "), added: added, remote: id)
        case "Episode":
            return Playable(kind: .episode, streamID: Self.number(id), title: seriesName ?? name, subtitle: "S\(season ?? 1) E\(number ?? 0) · \(name)",
                            art: seriesPoster ?? poster, fileExtension: "", source: mark, series: seriesID.map(Self.number), remote: id, show: seriesID)
        default: return nil
        }
    }

    func series(_ mark: String, group: String? = nil) -> Series? {
        guard type == "Series" else { return nil }
        var one = Series(id: Self.number(id), title: name, art: poster, plot: overview, rating: score, group: group, source: mark)
        one.genre = genres.isEmpty ? nil : genres.joined(separator: ", ")
        one.year = year
        one.added = added
        one.remote = id
        return one
    }

    /// The same as what The Movie Database has to say about a title from a provider, without asking it.
    var extra: TitleExtra {
        func names(_ type: String, _ most: Int = 3) -> [String] {
            var seen = Set<String>()
            return people.filter { $0.type == type && seen.insert($0.name).inserted }.prefix(most).map(\.name)
        }
        var seen = Set<String>()
        var out = TitleExtra(tmdb: tmdb)
        out.tagline = tagline
        out.plot = overview
        out.genres = genres
        out.minutes = seconds.map { max(1, $0 / 60) }
        out.age = age
        out.score = rating
        out.status = status
        out.directors = names("Director")
        out.writers = names("Writer")
        out.network = type == "Series" ? studio : nil
        out.countries = countries
        out.cast = people.filter { ["Actor", "GuestStar", ""].contains($0.type) && seen.insert($0.name).inserted }.prefix(20).map { CastMember(name: $0.name, role: $0.role, photo: $0.photo) }
        out.logo = logo
        out.backdrop = backdrop
        return out
    }

    var episode: Episode? {
        guard type == "Episode", !isMissing else { return nil }
        return Episode(id: Self.number(id), number: number ?? 0, season: season ?? 1, title: name, plot: overview, duration: seconds.map { "\(max(1, $0 / 60)) min" }, art: poster ?? backdrop,
                       fileExtension: "", released: premiere, rating: score, remote: id, played: played)
    }

    static func seasons(_ list: [JellyfinItem]) -> [Season] {
        Dictionary(grouping: list.compactMap(\.episode), by: \.season).map { Season(number: $0.key, episodes: $0.value.sorted { $0.number < $1.number }) }.sorted { $0.number < $1.number }
    }

    /// What was watched to the end, as lists of titles call it: a movie by itself, an episode by its show.
    static func seen(_ list: [JellyfinItem], _ mark: String) -> Set<String> {
        Set(list.filter { $0.played && ($0.type == "Movie" || $0.seriesID != nil) }.compactMap { $0.playable(mark).map(Library.watchedID) })
    }

    /// What was started, then the next episode of shows in progress. A show stands there once.
    static func points(resume: [JellyfinItem], next: [JellyfinItem], _ mark: String) -> [ResumePoint] {
        var shows = Set<String>(), out: [ResumePoint] = []
        for (list, waits) in [(resume, false), (next, true)] {
            for one in list where !one.isMissing {
                guard let item = one.playable(mark), waits || one.position > 0, shows.insert(one.seriesID ?? one.id).inserted else { continue }
                out.append(ResumePoint(item: item, seconds: waits ? 0 : one.position, duration: waits ? 0 : max(one.seconds ?? 0, one.position + 60)))
            }
        }
        return out
    }
}

// MARK: Playing

/// One version of a movie or episode: a file, or a stream that a catalog found.
struct JellyfinSource: Equatable, Identifiable {
    struct Text: Equatable { let name: String; let language: String?; let address: String }

    let id: String
    let name: String
    /// More about it, where the server says it in words, line by line.
    let about: String?
    /// Who found it, where the server asks around.
    let finder: String?
    let badges: [String]
    let bytes: Int?
    /// What the place that the server sends us on to wants to hear.
    let headers: [String: String]
    /// The same for versions that belong together, such as one release of a whole season.
    let family: String?
    /// The server's own way to convert it for a player that can't play the file.
    let converted: String?
    let texts: [Text]
    let index: Int

    /// "4K", where the server knows.
    var sharpness: String? { badges.first { $0.hasSuffix("K") || $0.hasSuffix("p") } }

    /// "4K · HDR · 5.1 · 12.4 GB"
    var facts: String {
        var parts = badges
        if let bytes, bytes > 0 { parts.append(bytes >= 1_000_000_000 ? String(format: "%.1f GB", Double(bytes) / 1e9) : "\(max(1, bytes / 1_000_000)) MB") }
        return parts.joined(separator: " · ")
    }

    static func badges(_ streams: [KeyedDecodingContainer<AnyKey>]) -> [String] {
        let video = streams.first { $0.string("Type") == "Video" }, sound = streams.filter { $0.string("Type") == "Audio" }.compactMap { $0.int("Channels") }.max()
        let range = video?.string("VideoRangeType") ?? video?.string("VideoRange") ?? ""
        var out = FileBadges.of(width: video?.int("Width"), height: video?.int("Height"), transfer: nil, channels: sound)
        let light = range.hasPrefix("DOVI") ? "Dolby Vision" : range == "HLG" ? "HLG" : range.hasPrefix("HDR10Plus") ? "HDR10+" : range.hasPrefix("HDR") ? "HDR" : nil
        if let light { out.insert(light, at: out.first.map { $0.hasSuffix("K") || $0.hasSuffix("p") } == true ? 1 : 0) }
        return out
    }

    /// What can be played, in the server's order, the name of this session, and what the server has to say besides, such as who didn't answer it.
    static func read(_ data: Data) -> (sources: [JellyfinSource], session: String?, notes: [String]) {
        guard let page = try? JSONDecoder().decode(JellyfinObject.self, from: data).fields else { return ([], nil, []) }
        let session = page.string("PlaySessionId")
        // Along with this comes a stand-in that says so in moving pictures.
        guard page.string("ErrorCode") == nil else { return ([], session, []) }
        let all = page.objects("MediaSources"), isNote = { (one: KeyedDecodingContainer<AnyKey>) in one.string("Type") == "Placeholder" }
        let notes = all.filter(isNote).compactMap { one -> String? in
            let more = one.object("aiostreams")
            let words = [more?.string("name") ?? one.string("Name"), more?.string("description")].compactMap { $0.map(line) }.filter { !$0.isEmpty }
            return words.isEmpty ? nil : words.joined(separator: ": ")
        }
        let sources = all.filter { !isNote($0) }.enumerated().compactMap { index, one -> JellyfinSource? in
            let more = one.object("aiostreams")
            // The first one goes by the title's ID, whichever it is that day. A name of its own stays the same in every list.
            guard let id = more?.string("id") ?? one.string("Id") else { return nil }
            var headers: [String: String] = [:]
            if let sent = one.object("RequiredHttpHeaders") { for key in sent.allKeys { headers[key.stringValue.lowercased()] = sent.string(key.stringValue) } }
            let streams = one.objects("MediaStreams")
            let texts = streams.compactMap { stream -> Text? in
                guard stream.string("Type") == "Subtitle", stream.string("DeliveryMethod") == "External" || stream.flag("IsExternal") == true,
                      let address = stream.string("DeliveryUrl") else { return nil }
                return Text(name: stream.string("DisplayTitle", "Title", "Language") ?? "Subtitles", language: stream.string("Language"), address: address)
            }
            let name = more?.string("name") ?? one.string("Name") ?? "Version \(index + 1)"
            return JellyfinSource(id: id, name: line(name), about: more?.string("description").map { lines($0).joined(separator: "\n") }, finder: more?.string("addon").flatMap { $0.isEmpty ? nil : $0 }, badges: badges(streams), bytes: one.int("Size"),
                                  headers: headers, family: more?.string("bingeGroup"), converted: one.string("TranscodingUrl"), texts: texts, index: index)
        }
        return (sources, session, notes)
    }

    private static func lines(_ text: String) -> [String] { text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    /// Catalogs write several lines, and a name has one.
    private static func line(_ text: String) -> String { lines(text).joined(separator: " · ") }

    /// The subtitles to load along with it, those in the wanted language first. Some servers offer a hundred, and each one is a download.
    func texts(_ language: PlayerSettings.Language, most: Int = 8) -> [Text] {
        let fits = { (one: Text) in language != .automatic && (language.fits(one.name) || one.language.map(language.fits) == true) }
        return Array((texts.filter(fits) + texts.filter { !fits($0) }).prefix(most))
    }
}

extension EpisodeMarks {
    /// The parts a Jellyfin server knows, from a plugin of its own.
    static func jellyfin(_ data: Data) -> EpisodeMarks {
        let kinds: [String: Kind] = ["Intro": .intro, "Recap": .recap, "Outro": .credits]
        guard let page = try? JSONDecoder().decode(JellyfinObject.self, from: data).fields else { return EpisodeMarks() }
        return EpisodeMarks(parts: page.objects("Items").compactMap { one in
            guard let kind = one.string("Type").flatMap({ kinds[$0] }), let start = JellyfinItem.seconds(one.int("StartTicks")) else { return nil }
            return Part(kind: kind, start: start, end: JellyfinItem.seconds(one.int("EndTicks")).flatMap { $0 > start ? $0 : nil })
        })
    }
}

// MARK: Asking

enum JellyfinError: LocalizedError, Equatable {
    case address, unreachable, stranger, password, signedOut, noCode, http(Int)

    var errorDescription: String? {
        switch self {
        case .address: return "That isn't an address. Type it as you do in a browser, such as jellyfin.example.com or mynas.local:8096."
        case .unreachable: return "Your Jellyfin server doesn't answer. Check that it is on, and that this Apple TV can reach it."
        case .stranger: return "Something answers there, but it isn't a Jellyfin server."
        case .password: return "The name or password isn't right."
        case .signedOut: return "Your Jellyfin server has signed Thor out. Sign in again in Settings > Connections > Jellyfin."
        case .noCode: return "Quick Connect is switched off on this server. Sign in with your name and password."
        case .http(let code): return "Your Jellyfin server answered with error \(code)."
        }
    }
}

struct JellyfinClient {
    let server: String
    var token: String?
    var user: String?
    /// The same for as long as Thor is installed, so that the server lists this Apple TV once.
    let device: String
    var version = "1"
    var session: URLSession = .shared

    init(server: String, device: String, version: String, session: URLSession = .shared) {
        self.server = server
        self.device = device
        self.version = version
        self.session = session
    }

    init(_ login: JellyfinLogin, device: String, version: String, session: URLSession = .shared) {
        self.init(server: login.server, device: device, version: version, session: session)
        token = login.token
        user = login.userID
    }

    /// How a client introduces itself. The key never goes into an address here, only into those that players open.
    var introduction: String {
        "MediaBrowser Client=\"Thor\", Device=\"Apple TV\", DeviceId=\"\(device)\", Version=\"\(version)\"" + (token.map { ", Token=\"\($0)\"" } ?? "")
    }

    func request(_ path: String, _ query: [(String, String?)] = [], method: String = "GET", body: [String: Any]? = nil, patience: TimeInterval = 30) -> URLRequest? {
        guard var parts = URLComponents(string: server + path) else { return nil }
        let given = query.compactMap { name, value in value.map { URLQueryItem(name: name, value: $0) } }
        if !given.isEmpty {
            parts.queryItems = given
            // A plus stands for a space to a server, and URLComponents leaves it as it is.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: patience)
        request.httpMethod = method
        request.setValue(introduction, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Thor/\(version)", forHTTPHeaderField: "User-Agent")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    @discardableResult
    func ask(_ path: String, _ query: [(String, String?)] = [], method: String = "GET", body: [String: Any]? = nil, patience: TimeInterval = 30) async throws -> Data {
        guard let request = self.request(path, query, method: method, body: body, patience: patience) else { throw JellyfinError.address }
        let answer: (data: Data, code: Int)
        do { answer = try await Self.load(request, session) } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            // The system's own words name the address.
            throw JellyfinError.unreachable
        }
        if answer.code == 401 { throw token == nil ? JellyfinError.password : JellyfinError.signedOut }
        guard (200..<300).contains(answer.code) else { throw JellyfinError.http(answer.code) }
        return answer.data
    }

    /// Ends early when nobody is waiting for it any more, such as a search that went on.
    private static func fetch(_ request: URLRequest, _ session: URLSession) async throws -> (Data, URLResponse) {
        #if canImport(FoundationNetworking)
        return try await withCheckedThrowingContinuation { done in
            session.dataTask(with: request) { data, answer, error in
                if let answer, error == nil { done.resume(returning: (data ?? Data(), answer)) } else { done.resume(throwing: error ?? URLError(.badServerResponse)) }
            }.resume()
        }
        #else
        return try await session.data(for: request)
        #endif
    }

    private static func load(_ request: URLRequest, _ session: URLSession) async throws -> (data: Data, code: Int) {
        let (data, answer) = try await fetch(request, session)
        return (data, (answer as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private func page(_ path: String, _ query: [(String, String?)], patience: TimeInterval = 30) async throws -> JellyfinPage {
        let data = try await ask(path, [("UserId", user)] + query, patience: patience)
        guard let page = try? JSONDecoder().decode(JellyfinPage.self, from: data) else { throw JellyfinError.stranger }
        return page
    }

    // MARK: Signing in

    /// Looks for a server at each likely address.
    static func find(_ typed: String, device: String, version: String, session: URLSession = .shared) async throws -> JellyfinServer {
        let choices = JellyfinServer.addresses(typed)
        guard !choices.isEmpty else { throw JellyfinError.address }
        var trouble = JellyfinError.unreachable
        for address in choices {
            try Task.checkCancellation()
            let path = "/System/Info/Public"
            guard let request = JellyfinClient(server: address, device: device, version: version).request(path, patience: 10) else { continue }
            guard let (data, answer) = try? await fetch(request, session) else { continue }
            // Sent on from http to https: the real address is where it ended up, or what is posted later would get lost on the way.
            let end = answer.url.map { url -> String in
                var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
                parts?.query = nil
                return parts?.string ?? address
            } ?? address
            let real = end.lowercased().hasSuffix(path.lowercased()) ? String(end.dropLast(path.count)) : address
            if let found = JellyfinServer.read(data, address: real) { return found }
            trouble = .stranger
        }
        throw trouble
    }

    func people() async -> [JellyfinPerson] { (try? await ask("/Users/Public", patience: 10)).map(JellyfinPerson.list) ?? [] }

    func signIn(_ name: String, _ password: String, at server: JellyfinServer) async throws -> JellyfinLogin {
        try Self.login(await ask("/Users/AuthenticateByName", method: "POST", body: ["Username": name, "Pw": password]), at: server)
    }

    /// Quick Connect: a code to type where someone is signed in already, and a secret to ask with whether that has happened.
    func code() async throws -> (code: String, secret: String) {
        let data: Data
        do { data = try await ask("/QuickConnect/Initiate", method: "POST", patience: 10) } catch JellyfinError.unreachable { throw JellyfinError.unreachable } catch { throw JellyfinError.noCode }
        guard let page = try? JSONDecoder().decode(JellyfinObject.self, from: data).fields, let code = page.string("Code"), let secret = page.string("Secret") else { throw JellyfinError.noCode }
        return (code, secret)
    }

    func isApproved(_ secret: String) async throws -> Bool {
        let data = try await ask("/QuickConnect/Connect", [("secret", secret)], patience: 10)
        return (try? JSONDecoder().decode(JellyfinObject.self, from: data).fields)?.flag("Authenticated") ?? false
    }

    func signIn(secret: String, at server: JellyfinServer) async throws -> JellyfinLogin {
        try Self.login(await ask("/Users/AuthenticateWithQuickConnect", method: "POST", body: ["Secret": secret]), at: server)
    }

    static func login(_ data: Data, at server: JellyfinServer) throws -> JellyfinLogin {
        guard let page = try? JSONDecoder().decode(JellyfinObject.self, from: data).fields, let token = page.string("AccessToken"), let user = page.object("User"), let id = user.string("Id") else { throw JellyfinError.stranger }
        return JellyfinLogin(server: server.address, serverID: server.id, serverName: server.name, userID: id, userName: user.string("Name") ?? "", token: token, catalogs: server.catalogs)
    }

    func signOut() async { _ = try? await ask("/Sessions/Logout", method: "POST", patience: 8) }

    // MARK: What there is

    func views() async throws -> [JellyfinItem] { try await page("/UserViews", []).items }

    /// What lists need: a poster, a picture for behind it, the name as drawn, and enough to sort and filter by.
    private static let listed: [(String, String?)] = [("Fields", "Overview,Genres,DateCreated,ProviderIds,ProductionLocations"), ("ImageTypeLimit", "1"), ("EnableImageTypes", "Primary,Backdrop,Logo")]

    func list(in library: String, types: String, from start: Int, most: Int, sorted: Bool, genre: String? = nil, patience: TimeInterval = 60) async throws -> JellyfinPage {
        var query: [(String, String?)] = [("ParentId", library), ("IncludeItemTypes", types), ("Recursive", "true"), ("StartIndex", String(start)), ("Limit", String(most)), ("Genres", genre)]
        // A catalog's own order is what it is about, such as what is popular.
        if sorted { query += [("SortBy", "DateCreated,SortName"), ("SortOrder", "Descending")] }
        return try await page("/Items", query + Self.listed, patience: patience)
    }

    /// The sets inside a library of collections.
    func sets(in library: String, most: Int) async throws -> [JellyfinItem] {
        try await page("/Items", [("ParentId", library), ("StartIndex", "0"), ("Limit", String(most))]).items.filter { $0.type == "BoxSet" }
    }

    func genres(of library: String) async throws -> [String] { try await page("/Genres", [("ParentId", library)]).items.map(\.name) }

    func search(_ words: String, types: String) async throws -> [JellyfinItem] {
        let query: [(String, String?)] = [("SearchTerm", words), ("IncludeItemTypes", types), ("Recursive", "true"), ("StartIndex", "0"), ("Limit", "60")]
        return try await page("/Items", query + Self.listed).items
    }

    /// Subtitles the server's own plugin finds. `language` in three letters, such as "eng". The account has to be allowed to manage subtitles.
    func remoteSubtitles(_ item: String, language: String) async throws -> [SubtitleSearch.Found] {
        let data = try await ask("/Items/\(item)/RemoteSearch/Subtitles/\(language)", patience: 20)
        guard let found = SubtitleSearch.readServer(data) else { throw JellyfinError.stranger }
        return found
    }

    /// The file of one of them. Nothing is saved on the server.
    func remoteSubtitle(_ id: String) async throws -> Data {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove("/")
        return try await ask("/Providers/Subtitles/Subtitles/\(id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id)")
    }

    /// What has this actor in it, or is from this studio.
    func works(_ name: String, studio: Bool) async throws -> [JellyfinItem] {
        let query: [(String, String?)] = [(studio ? "Studios" : "Person", name), ("IncludeItemTypes", "Movie,Series"), ("Recursive", "true"),
                                          ("SortBy", "PremiereDate"), ("SortOrder", "Descending"), ("StartIndex", "0"), ("Limit", "60")]
        return try await page("/Items", query + Self.listed).items
    }

    /// A catalog looks for streams when it is asked for sources, which takes long, so those are left out there.
    func item(_ id: String, sources: Bool) async throws -> JellyfinItem {
        let fields = "Overview,Genres,DateCreated,ProviderIds,People,Studios,Taglines,ProductionLocations,RemoteTrailers" + (sources ? ",MediaSources" : "")
        guard let one = try await page("/Items", [("Ids", id), ("Fields", fields)]).items.first else { throw JellyfinError.http(404) }
        return one
    }

    func episodes(of series: String) async throws -> [JellyfinItem] { try await page("/Shows/\(series)/Episodes", [("Fields", "Overview")], patience: 60).items }

    private func few(_ path: String, _ query: [(String, String?)]) async throws -> [JellyfinItem] { try await page(path, query + Self.listed).items }

    func resume() async throws -> [JellyfinItem] { try await few("/UserItems/Resume", [("Limit", "24"), ("MediaTypes", "Video")]) }
    func nextUp() async throws -> [JellyfinItem] { try await few("/Shows/NextUp", [("Limit", "20"), ("EnableResumable", "false")]) }

    func favorites() async throws -> [JellyfinItem] {
        try await few("/Items", [("Recursive", "true"), ("Filters", "IsFavorite"), ("IncludeItemTypes", "Movie,Series"), ("StartIndex", "0"), ("Limit", "200")])
    }

    /// Forgets how far someone got, and that they watched it.
    func unwatch(_ id: String) async throws { try await ask("/UserPlayedItems/\(id)", [("userId", user)], method: "DELETE") }

    func watch(_ id: String) async throws { try await ask("/UserPlayedItems/\(id)", [("userId", user)], method: "POST") }

    func setFavorite(_ id: String, _ on: Bool) async throws { try await ask("/UserFavoriteItems/\(id)", [("userId", user)], method: on ? "POST" : "DELETE") }

    /// Movies and episodes that were watched to the end, the latest first. `whole` is false for only the latest, or if the server stopped answering
    /// on the way. A server made of catalogs looks each title up, so it is asked for fewer.
    func history(catalogs: Bool, everything: Bool) async throws -> (items: [JellyfinItem], whole: Bool) {
        let step = catalogs ? 100 : 500, calls = everything ? 20 : 1
        var items: [JellyfinItem] = []
        for call in 0..<calls {
            let start = call * step, found: JellyfinPage
            do {
                found = try await page("/Items", [("Recursive", "true"), ("Filters", "IsPlayed"), ("IncludeItemTypes", "Movie,Episode"), ("SortBy", "DatePlayed"), ("SortOrder", "Descending"),
                                                  ("StartIndex", String(start)), ("Limit", String(step)), ("EnableImages", "false")], patience: 60)
            } catch {
                if items.isEmpty { throw error }
                return (items, false)
            }
            items += found.items
            // By what was asked for: a page can be short of titles that the server couldn't look up.
            if found.items.isEmpty || start + step >= found.total { return (items, true) }
        }
        return (items, everything)
    }

    // MARK: Everything

    private struct Plan { let id: String; let name: String; let types: String; var genre: String? }

    /// All movies and shows by library, in the server's order. One library that fails is left out, unless they all do.
    /// A catalog can go on forever, so of those it is the first hundred. The rest is found by searching.
    func gather(catalogs: Bool) async throws -> [JellyfinGroup] {
        var plans: [Plan] = []
        for view in try await views() {
            switch view.collection {
            case "movies"?, "tvshows"?, nil:
                let types = view.collection == "movies" ? "Movie" : view.collection == "tvshows" ? "Series" : "Movie,Series"
                if view.needsGenre {
                    // Lists nothing until a genre is picked.
                    let genres = (try? await genres(of: view.id)) ?? []
                    plans += genres.prefix(20).map { Plan(id: view.id, name: "\(view.name): \($0)", types: types, genre: $0) }
                } else { plans.append(Plan(id: view.id, name: view.name, types: types)) }
            case "boxsets"?:
                let sets = (try? await sets(in: view.id, most: 24)) ?? []
                plans += sets.map { Plan(id: $0.id, name: $0.name, types: "Movie,Series") }
            default: testLog("Jellyfin: \(view.name) left out, it holds \(view.collection ?? "nothing named")")
            }
        }
        // Every catalog gets a row before any of them gets its next genre.
        var turns: [String: Int] = [:], ranked: [(turn: Int, place: Int)] = []
        for (place, plan) in plans.enumerated() {
            ranked.append((turns[plan.id, default: 0], place))
            turns[plan.id, default: 0] += 1
        }
        let all = ranked.sorted { ($0.turn, $0.place) < ($1.turn, $1.place) }.prefix(120).map(\.place).sorted().map { plans[$0] }
        var found: [Int: JellyfinGroup] = [:], trouble: Error?
        // A few at a time: some of these run on very small computers.
        for start in stride(from: 0, to: all.count, by: 4) {
            try Task.checkCancellation()
            await withTaskGroup(of: (Int, Result<JellyfinGroup, Error>).self) { group in
                for i in start..<min(start + 4, all.count) {
                    let plan = all[i]
                    group.addTask {
                        do { return (i, .success(try await self.whole(plan, catalogs: catalogs))) } catch { return (i, .failure(error)) }
                    }
                }
                for await (i, answer) in group {
                    switch answer {
                    case .success(let one): found[i] = one
                    case .failure(let error): trouble = trouble ?? error
                    }
                }
            }
        }
        // A catalog that was asked for the first time can be too slow, or still empty. Each gets one more try, by itself.
        if catalogs, trouble as? JellyfinError != .signedOut {
            for i in all.indices.filter({ found[$0]?.items.isEmpty != false }).prefix(8) {
                try Task.checkCancellation()
                do { found[i] = try await whole(all[i], catalogs: catalogs, patience: 45) } catch { testLog("Jellyfin: \(all[i].name) didn't answer, \(error.localizedDescription)") }
            }
        }
        for (i, plan) in all.enumerated() { testLog("Jellyfin: \(plan.name) (\(plan.types)): \(found[i].map { String($0.items.count) } ?? "no answer")") }
        try Task.checkCancellation()
        if let trouble, found.isEmpty || trouble as? JellyfinError == .signedOut { throw trouble }
        return found.sorted { $0.key < $1.key }.map(\.value).filter { !$0.items.isEmpty }
    }

    private func whole(_ plan: Plan, catalogs: Bool, patience: TimeInterval? = nil) async throws -> JellyfinGroup {
        let most = catalogs ? 100 : 6000, step = catalogs ? 100 : 500
        var items: [JellyfinItem] = [], calls = 0
        while items.count < most, calls < 12 {
            calls += 1
            let page: JellyfinPage
            do { page = try await list(in: plan.id, types: plan.types, from: items.count, most: step, sorted: !catalogs, genre: plan.genre, patience: patience ?? (catalogs ? 25 : 60)) } catch {
                // What there is so far is better than nothing.
                if items.isEmpty { throw error }
                break
            }
            items += page.items
            if page.items.isEmpty || items.count >= page.total { break }
        }
        return JellyfinGroup(id: plan.genre.map { "\(plan.id):\($0)" } ?? plan.id, name: plan.name, items: items)
    }

    // MARK: Playing

    /// `convert` asks a real server to make something of a file that even VLC can't play, or that the network is too slow for.
    /// `ask` is for servers made of catalogs.
    func sources(of id: String, from start: Int, convert: Bool, ask extra: CatalogAsk? = nil, patience: TimeInterval = 60) async throws -> (sources: [JellyfinSource], session: String?, notes: [String]) {
        let body = question(from: start, convert: convert, extra)
        // Looking for streams takes some catalogs a good while.
        return JellyfinSource.read(try await ask("/Items/\(id)/PlaybackInfo", [("UserId", user)], method: "POST", body: body, patience: patience))
    }

    /// What a server made of catalogs wants to know beyond what every other does.
    enum CatalogAsk: Equatable {
        /// All there is, not just the few that it has ready. `again` has it look anew.
        case list(again: Bool)
        /// One from that list, by its name. The server then gets it ready, and finds subtitles for it.
        case one(String)
    }

    func question(from start: Int, convert: Bool, _ extra: CatalogAsk? = nil) -> [String: Any] {
        var body: [String: Any] = [
            "UserId": user ?? "", "StartTimeTicks": start * 10_000_000, "EnableDirectPlay": !convert, "EnableDirectStream": !convert, "EnableTranscoding": true,
            "MaxStreamingBitrate": convert ? 20_000_000 : 400_000_000,
            // The players send what a stream's server asks for. Without this, some servers leave such streams out.
            "EnableRequiredHttpHeaders": true,
        ]
        let text = ["srt", "subrip", "ass", "ssa", "vtt"].map { ["Format": $0, "Method": "External"] }
        let h264: [String: Any] = ["Type": "Video", "Context": "Streaming", "Protocol": "hls", "Container": "ts", "VideoCodec": "h264", "AudioCodec": "aac,ac3", "MaxAudioChannels": "6", "BreakOnNonKeyFrames": true]
        // Without a list of its own a container or codec counts as playable, and VLC plays nearly all of them.
        let plays: [[String: String]] = convert ? [] : [["Type": "Video"]]
        let profile: [String: Any] = ["Name": "Thor", "MaxStreamingBitrate": convert ? 20_000_000 : 400_000_000, "DirectPlayProfiles": plays,
                                      "TranscodingProfiles": [h264], "SubtitleProfiles": text]
        body["DeviceProfile"] = profile
        if extra != nil { body["AllVersions"] = true }
        switch extra {
        case .list(let again)?:
            body["Fresh"] = true
            // Those come with the one that is played.
            body["SkipSubtitles"] = true
            if again { body["Refresh"] = true }
        case .one(let name)?: body["MediaSourceId"] = name
        case nil: break
        }
        return body
    }

    /// The address a player opens. It can't send a header, so the key goes along in it.
    func address(of source: JellyfinSource, item: String, session: String?, converted: Bool = false) -> URL? {
        if converted { return source.converted.flatMap(absolute) }
        return request("/Videos/\(item)/stream", [("static", "true"), ("mediaSourceId", source.id), ("playSessionId", session), ("deviceId", device), ("ApiKey", token)])?.url
    }

    func address(of text: JellyfinSource.Text) -> URL? {
        guard let url = absolute(text.address), let token, text.address.hasPrefix("/"), url.query?.lowercased().contains("api") != true else { return absolute(text.address) }
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let asked = parts?.queryItems ?? []
        parts?.queryItems = asked + [URLQueryItem(name: "ApiKey", value: token)]
        return parts?.url
    }

    /// The server writes addresses of its own from its root.
    private func absolute(_ path: String) -> URL? {
        guard path.hasPrefix("/") else { return URL(string: path) }
        // Where the server has a path itself, some write that along and some don't.
        if let own = URLComponents(string: server), !own.path.isEmpty, path.hasPrefix(own.path + "/") { return URL(string: String(server.dropLast(own.path.count)) + path) }
        return URL(string: server + path)
    }

    func marks(of id: String) async -> EpisodeMarks {
        guard let data = try? await ask("/MediaSegments/\(id)", [("includeSegmentTypes", "Intro"), ("includeSegmentTypes", "Recap"), ("includeSegmentTypes", "Outro")], patience: 15) else { return EpisodeMarks() }
        return EpisodeMarks.jellyfin(data)
    }

    enum Moment: String { case start = "/Sessions/Playing", progress = "/Sessions/Playing/Progress", stop = "/Sessions/Playing/Stopped" }

    func report(_ moment: Moment, item: String, source: String?, session: String?, seconds: Int, duration: Int, paused: Bool, converted: Bool) async throws {
        var body: [String: Any] = ["ItemId": item, "PositionTicks": max(0, seconds) * 10_000_000]
        body["MediaSourceId"] = source
        body["PlaySessionId"] = session
        // Where a server only knows about how long a title is, this tells it what its end is.
        if duration > 0 { body["RunTimeTicks"] = duration * 10_000_000 }
        if moment != .stop {
            body["IsPaused"] = paused
            body["CanSeek"] = true
            body["PlayMethod"] = converted ? "Transcode" : "DirectPlay"
        }
        try await ask(moment.rawValue, method: "POST", body: body, patience: 15)
    }
}

/// A library, a collection or a catalog, with what is in it.
struct JellyfinGroup {
    let id: String
    let name: String
    let items: [JellyfinItem]
}

/// What the server hears of all that the player says: the start, a sign of life every ten seconds, a pause, the end.
struct JellyfinBeat {
    private var item: String?
    private var last = Date.distantPast
    private var paused = false

    init() {}

    mutating func next(_ id: String, _ state: TrackSession.State, now: Date = Date()) -> JellyfinClient.Moment? {
        switch state {
        case .playing:
            if item != id { item = id; last = now; paused = false; return .start }
            guard paused || now.timeIntervalSince(last) >= 10 else { return nil }
            last = now
            paused = false
            return .progress
        case .paused:
            guard item == id, !paused else { return nil }
            paused = true
            last = now
            return .progress
        case .stopped:
            guard item == id else { return nil }
            item = nil
            return .stop
        }
    }
}

// MARK: Live channels of a server made of catalogs

/// Such a server's channels stand in the guide in groups of their own, after the provider's. A channel is a `Playable` like any
/// other, and its `link` names it on the server. The address with the key is only made as it plays, so that it is never saved.
enum ServerLive {
    static let prefix = "server:"
    /// The group with all of them. Never a genre's name, which can't be empty.
    static let all = prefix

    static func owns(_ group: String) -> Bool { group.hasPrefix(prefix) }
    static func genre(of group: String) -> String? { group == all ? nil : String(group.dropFirst(prefix.count)) }
    /// The channel's name on the server. Nil for a provider's channel.
    static func id(_ link: String?) -> String? { link.flatMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil } }

    static func groups(_ genres: [String]) -> [Category] {
        [Category(id: all, name: "Server · All channels")] + genres.prefix(40).map { Category(id: prefix + $0, name: "Server · \($0)") }
    }

    static func channel(_ item: JellyfinItem, group: String, mark: String) -> Playable {
        Playable(kind: .live, streamID: JellyfinItem.number(item.id), title: item.name, art: item.poster, fileExtension: "",
                 group: group, source: mark, link: prefix + item.id)
    }

    static func programmes(_ data: Data) -> [Programme] {
        guard let page = try? JSONDecoder().decode(JellyfinObject.self, from: data).fields else { return [] }
        return page.objects("Items").compactMap { one -> Programme? in
            guard let name = one.string("Name"), let start = one.string("StartDate").flatMap(JellyfinItem.stamp),
                  let end = one.string("EndDate").flatMap(JellyfinItem.stamp), end > start else { return nil }
            return Programme(title: name, summary: one.string("Overview"), start: Date(timeIntervalSince1970: TimeInterval(start)),
                             end: Date(timeIntervalSince1970: TimeInterval(end)))
        }.sorted { $0.start < $1.start }
    }
}

extension JellyfinClient {
    /// The names its channels are grouped by. Nil when it has no live channels.
    func liveGenres() async throws -> [String]? {
        let views = try JSONDecoder().decode(JellyfinPage.self, from: await ask("/UserViews", patience: 8)).items
        guard let view = views.first(where: { $0.collection == "livetv" }) else { return nil }
        let data = try? await ask("/Genres", [("ParentId", view.id)], patience: 8)
        return data.flatMap { try? JSONDecoder().decode(JellyfinPage.self, from: $0) }?.items.map(\.name) ?? []
    }

    func liveChannels(genre: String?) async throws -> [JellyfinItem] {
        let data = try await ask("/LiveTv/Channels", [("UserId", user), ("Genres", genre), ("Limit", "500")], patience: 30)
        return try JSONDecoder().decode(JellyfinPage.self, from: data).items
    }

    func programmes(of channel: String) async throws -> [Programme] {
        let now = ISO8601DateFormatter().string(from: Date())
        return ServerLive.programmes(try await ask("/LiveTv/Programs", [("UserId", user), ("ChannelIds", channel), ("MinEndDate", now), ("Limit", "40")], patience: 20))
    }

    /// The server sends the player on to where the channel is.
    func liveAddress(of channel: String) -> URL? {
        request("/Videos/\(channel)/stream", [("static", "true"), ("deviceId", device), ("ApiKey", token)])?.url
    }
}
