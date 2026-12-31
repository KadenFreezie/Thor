import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Tells Trakt and Simkl what is being watched. This file knows what to say and how to read the answers;
// App/Tracker.swift does the talking.

/// A film or an episode, in the words these services understand.
struct Watched: Equatable {
    enum Kind: Equatable { case movie, episode(season: Int, number: Int) }
    let kind: Kind
    /// The film's name, or the show's.
    let title: String
    let year: Int?
    /// Its number at The Movie Database, or the show's. Many providers send it along.
    let tmdb: Int?

    /// Nil for anything that isn't a film or an episode.
    init?(_ item: Playable, tmdb: Int? = nil, year: Int? = nil) {
        let name = Self.name(item.title)
        switch item.kind {
        case .movie: kind = .movie
        case .episode:
            guard let place = Self.place(item.subtitle) else { return nil }
            kind = .episode(season: place.season, number: place.number)
        case .live, .series: return nil
        }
        title = name.title
        self.year = name.year ?? item.year ?? year
        self.tmdb = item.tmdb ?? tmdb
    }

    /// "S2 E5 · The name", as Episode.playable writes it.
    static func place(_ subtitle: String?) -> (season: Int, number: Int)? {
        guard let parts = subtitle?.split(separator: " ", maxSplits: 2), parts.count >= 2, parts[0].hasPrefix("S"), parts[1].hasPrefix("E"),
              let season = Int(parts[0].dropFirst()), let number = Int(parts[1].dropFirst()), season >= 0, number > 0 else { return nil }
        return (season, number)
    }

    // MARK: Names

    /// What providers write in front of a name: a language, a country, a quality or a service.
    private static let tags: Set<String> = [
        "EN", "ENG", "US", "USA", "UK", "GB", "CA", "AU", "FR", "DE", "GER", "ES", "SPA", "IT", "ITA", "PT", "POR", "BR", "NL", "PL", "TR", "AR", "RU", "RO",
        "GR", "SE", "SW", "NO", "DK", "FI", "IN", "HI", "KR", "JP", "CN", "AL", "BG", "HU", "CZ", "LAT", "LATINO", "MULTI", "VO", "VOST", "VOSTFR", "SUB", "DUB",
        "4K", "8K", "UHD", "FHD", "HD", "SD", "HDR", "3D", "NF", "AMZ", "AMZN", "DSNP", "MAX", "ATV", "VOD",
    ]

    /// "EN - Inception (2010) 4K" becomes "Inception" and 2010.
    static func name(_ raw: String) -> (title: String, year: Int?) {
        var text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while let rest = withoutTag(text) { text = rest }
        var year: Int?
        // Everything after a year in brackets is about the file.
        if text.utf8.contains(where: { $0 == 40 || $0 == 91 }),
           let found = text.range(of: #"[(\[](19|20)\d\d[)\]](?!.*[(\[](19|20)\d\d[)\]])"#, options: .regularExpression), found.lowerBound > text.startIndex {
            year = Int(text[found].dropFirst().dropLast())
            text = String(text[..<found.lowerBound])
        } else if text.last?.isNumber == true, let found = text.range(of: #" [-–] (19|20)\d\d$"#, options: .regularExpression) {
            year = Int(text[found].suffix(4))
            text = String(text[..<found.lowerBound])
        }
        // A number at the end without a sign stays: it belongs to names such as "Blade Runner 2049".
        let extra = #"(?i) *([(\[][^()\[\]]*[)\]]|\b(4K|UHD|FHD|HD|HDR|HDR10\+?|HEVC|[xh]\.?26[45]|2160p|1080p|720p|WEB-?DL|WEBRip|BluRay|MULTI))$"#
        while mayEndInExtra(text), let found = text.range(of: extra, options: .regularExpression), found.lowerBound > text.startIndex { text = String(text[..<found.lowerBound]) }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " -–|:"))
        return (text.isEmpty ? raw.trimmingCharacters(in: .whitespaces) : text, year)
    }

    /// How every ending that `name` takes off ends. Looking here first saves a pattern search for most names, and a whole library has many.
    private static let endings = [")", "]", "4k", "hd", "hdr", "hdr10", "hdr10+", "hevc", "264", "265", "2160p", "1080p", "720p", "web-dl", "webdl",
                                  "webrip", "bluray", "multi"]

    private static func mayEndInExtra(_ text: String) -> Bool {
        let tail = text.suffix(6).lowercased()
        return endings.contains { tail.hasSuffix($0) }
    }

    private static func withoutTag(_ text: String) -> String? {
        // A tag begins with a sign, or with two capitals or digits. Most names begin with neither.
        var start = text.unicodeScalars.makeIterator()
        guard let first = start.next() else { return nil }
        func shouts(_ c: Unicode.Scalar) -> Bool { c >= "A" && c <= "Z" || c >= "0" && c <= "9" }
        guard "|[(┃".unicodeScalars.contains(first) || shouts(first) && start.next().map(shouts) == true else { return nil }
        // "|EN| ", "[EN] " or "(4K) ", then "EN - ", "4K-EN - " or "EN | ". A colon is part of too many names ("IT: Welcome to Derry").
        guard let found = text.range(of: #"^([|\[(┃] ?[A-Z0-9+\- /]{2,12} ?[|\])┃]|[A-Z0-9]{2,6}([-+/ ][A-Z0-9]{2,6})?( [-–] | ?[|┃▎] ?)) *"#, options: .regularExpression),
              found.upperBound < text.endIndex else { return nil }
        let words = text[found].split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard !words.isEmpty, words.allSatisfy(tags.contains) else { return nil }
        return String(text[found.upperBound...])
    }

    /// For telling whether two names are the same.
    static func plain(_ name: String) -> String {
        GuideFile.plain(name.replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: ""))
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}

// MARK: When to say something

struct TrackEvent: Equatable {
    enum Action: String { case start, pause, stop }
    let action: Action
    /// In percent.
    let progress: Double
    /// From here on both services count something as watched.
    static let watched = 80.0
}

/// Follows one player, and picks out the moments worth telling. Neither service wants to hear more than that.
struct TrackSession {
    enum State { case playing, paused, stopped }
    private enum Phase { case idle, playing, paused }

    /// Seconds before anything is said, so that looking into something leaves no trace.
    static let patience: TimeInterval = 20

    private var key: String?
    private var phase = Phase.idle
    private var since: Date?
    private var settled = false

    init() {}

    mutating func report(_ key: String, _ state: State, seconds: Int, duration: Int, now: Date = Date()) -> TrackEvent? {
        if key != self.key { self = TrackSession(); self.key = key }
        guard duration > 0 else { return nil }
        // Below one percent Trakt refuses.
        let progress = (min(100, max(1, Double(seconds) * 100 / Double(duration))) * 100).rounded() / 100
        switch state {
        case .playing:
            guard phase != .playing else { return nil }
            if !settled {
                let start = since ?? now
                since = start
                guard now.timeIntervalSince(start) >= Self.patience else { return nil }
                settled = true
            }
            phase = .playing
            return TrackEvent(action: .start, progress: progress)
        case .paused:
            if !settled { since = nil }
            guard phase == .playing else { return nil }
            phase = .paused
            return TrackEvent(action: .pause, progress: progress)
        case .stopped:
            let before = phase
            phase = .idle
            // A pause has already left the place there.
            guard before == .playing || before == .paused && progress >= TrackEvent.watched else { return nil }
            return TrackEvent(action: .stop, progress: progress)
        }
    }
}

/// What still has to be sent to one service, in order.
struct TrackQueue {
    struct Job: Equatable {
        let event: TrackEvent
        let item: Playable
        /// Whose account it goes to.
        let profile: String
    }

    private(set) var jobs: [Job] = []
    var isEmpty: Bool { jobs.isEmpty }
    var first: Job? { jobs.first }

    /// Pausing and going on right away leaves only the last of the two. That something ended is never dropped.
    mutating func add(_ job: Job) {
        if let last = jobs.last, last.item.id == job.item.id, last.profile == job.profile, last.event.action != .stop { jobs.removeLast() }
        jobs.append(job)
    }

    mutating func next() -> Job? { jobs.isEmpty ? nil : jobs.removeFirst() }
}

// MARK: The two services

/// What lets Thor write to someone's account.
struct TrackKeys: Codable, Equatable {
    var access: String
    var refresh: String
    var expires: Date

    /// Both give a week. New ones are fetched a day early.
    func isOld(at now: Date) -> Bool { expires.timeIntervalSince(now) < 86_400 }
}

/// What the viewer needs for connecting.
struct TrackCode: Equatable {
    let device: String
    let user: String
    /// Where to type it.
    let page: String
    /// The same with the code already filled in, where there is such a page.
    let whole: String?
    let expires: Double
    let interval: Double
    var link: String { whole ?? page }
}

enum TrackService: String, Codable, CaseIterable, Identifiable {
    case trakt, simkl

    var id: String { rawValue }
    var name: String { self == .trakt ? "Trakt" : "Simkl" }

    /// Thor's public number there. It comes from project.yml. Without it the service isn't offered.
    var client: String? {
        (Bundle.main.object(forInfoDictionaryKey: self == .trakt ? "ThorTrakt" : "ThorSimkl") as? String)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    static var offered: [TrackService] { allCases.filter { $0.client != nil } }

    enum Failure: Error, Equatable { case unreadable }

    // MARK: Connecting

    private static let device = "urn:ietf:params:oauth:grant-type:device_code"

    func askForCode(client: String, version: String) -> URLRequest {
        switch self {
        case .trakt: return json("https://auth.trakt.tv/oauth/device/code", ["client_id": client], client, version)
        // Without the scope, Simkl only lets Thor read.
        case .simkl: return form("https://api.simkl.com/oauth2/device", [("client_id", client), ("scope", "media:read media:write")], version)
        }
    }

    func askForKeys(_ code: TrackCode, client: String, version: String) -> URLRequest {
        switch self {
        case .trakt: return json("https://auth.trakt.tv/oauth/device/token", ["code": code.device, "client_id": client], client, version)
        case .simkl: return form("https://api.simkl.com/oauth2/token", [("grant_type", Self.device), ("client_id", client), ("device_code", code.device)], version)
        }
    }

    func renew(_ keys: TrackKeys, client: String, version: String) -> URLRequest {
        switch self {
        case .trakt:
            // The address is a formality here, but Trakt's description of the call asks for one.
            return json("https://auth.trakt.tv/oauth/token", ["grant_type": "refresh_token", "refresh_token": keys.refresh, "client_id": client,
                                                              "redirect_uri": "https://github.com/KadenFreezie/Thor"], client, version)
        case .simkl:
            return form("https://api.simkl.com/oauth2/token", [("grant_type", "refresh_token"), ("client_id", client), ("refresh_token", keys.refresh)], version)
        }
    }

    func revoke(_ keys: TrackKeys, client: String, version: String) -> URLRequest {
        switch self {
        case .trakt: return json("https://auth.trakt.tv/oauth/revoke", ["token": keys.access, "client_id": client], client, version)
        case .simkl: return form("https://api.simkl.com/oauth2/revoke", [("client_id", client), ("token", keys.refresh)], version)
        }
    }

    static func code(_ data: Data) throws -> TrackCode {
        guard let c = try? JSONDecoder().decode(Bag.self, from: data).values, let device = c.string("device_code"), let user = c.string("user_code"),
              let page = c.string("verification_url", "verification_uri"), page.hasPrefix("https://") else { throw Failure.unreadable }
        return TrackCode(device: device, user: user, page: page, whole: c.string("verification_uri_complete").flatMap { $0.hasPrefix("https://") ? $0 : nil },
                         expires: Double(c.int("expires_in") ?? 600), interval: Double(max(1, c.int("interval") ?? 5)))
    }

    enum Reply: Equatable { case waiting, slower, granted(TrackKeys), expired, denied, readOnly, broken(Int) }

    /// What came back while waiting for the viewer to say yes.
    func reply(_ data: Data, _ status: Int, now: Date = Date()) -> Reply {
        if status == 200 {
            guard let keys = Self.keys(data, now: now) else { return .broken(status) }
            if self == .simkl, let scope = Self.word(data, "scope"), !scope.contains("media:write") { return .readOnly }
            return .granted(keys)
        }
        switch self {
        case .trakt:
            switch status {
            case 400: return .waiting
            case 429: return .slower
            case 404, 409, 410: return .expired
            case 418: return .denied
            case 500...: return .waiting
            default: return .broken(status)
            }
        case .simkl:
            switch Self.word(data, "error") {
            case "authorization_pending": return .waiting
            case "slow_down": return .slower
            case "expired_token": return .expired
            case "access_denied": return .denied
            default: return status == 429 ? .slower : status >= 500 ? .waiting : .broken(status)
            }
        }
    }

    /// `old` stands in where only one of the two is new.
    static func keys(_ data: Data, old: TrackKeys? = nil, now: Date = Date()) -> TrackKeys? {
        guard let c = try? JSONDecoder().decode(Bag.self, from: data).values, let access = c.string("access_token"),
              let refresh = c.string("refresh_token") ?? old?.refresh else { return nil }
        return TrackKeys(access: access, refresh: refresh, expires: now.addingTimeInterval(Double(c.int("expires_in") ?? 604_800)))
    }

    // MARK: Telling

    /// Nil when there is too little to go by, and it could end up as another film with the same name.
    func tell(_ event: TrackEvent, _ thing: Watched, trakt: Int? = nil, keys: TrackKeys, client: String, version: String) -> URLRequest? {
        var body: [String: Any] = ["progress": event.progress]
        var about: [String: Any] = ["title": thing.title]
        if let year = thing.year { about["year"] = year }
        switch self {
        case .trakt:
            switch thing.kind {
            case .movie:
                guard trakt != nil || thing.tmdb != nil else { return nil }
                let ids: [String: Int]? = trakt.map { ["trakt": $0] } ?? thing.tmdb.map { ["tmdb": $0] }
                about["ids"] = ids
                body["movie"] = about
            case .episode:
                guard let trakt else { return nil }
                body["episode"] = ["ids": ["trakt": trakt]]
            }
            var request = json("https://api.trakt.tv/scrobble/\(event.action.rawValue)", body, client, version)
            request.setValue("Bearer \(keys.access)", forHTTPHeaderField: "Authorization")
            return request
        case .simkl:
            guard thing.tmdb != nil || thing.year != nil else { return nil }
            if let tmdb = thing.tmdb { about["ids"] = ["tmdb": tmdb] }
            switch thing.kind {
            case .movie: body["movie"] = about
            case .episode(let season, let number):
                body["show"] = about
                body["episode"] = ["season": season, "number": number]
            }
            let query = "client_id=\(XtreamClient.escape(client))&app-name=thor&app-version=\(XtreamClient.escape(version))"
            var request = json("https://api.simkl.com/scrobble/\(event.action.rawValue)?\(query)", body, client, version)
            request.setValue("Bearer \(keys.access)", forHTTPHeaderField: "Authorization")
            return request
        }
    }

    enum Outcome: Equatable {
        case done
        /// Try again after so many seconds.
        case later(Double)
        /// The keys no longer work.
        case locked
        /// The service doesn't know this title.
        case unknown
        case refused(Int)
    }

    static func outcome(_ status: Int, _ data: Data, wait: String? = nil) -> Outcome {
        let wait = wait.flatMap(Double.init).map { min(120, max(1, $0)) }
        switch status {
        // 409: it was noted a moment ago already.
        case 200..<300, 409: return .done
        case 401: return .locked
        case 404: return .unknown
        case 429: return .later(wait ?? 20)
        // Simkl's way of saying that it is still busy with the last one.
        case 400 where String(decoding: data, as: UTF8.self).contains("RATE_LIMIT"): return .later(wait ?? 20)
        case 0, 500...: return .later(wait ?? 15)
        default: return .refused(status)
        }
    }

    // MARK: Finding a title at Trakt

    /// Trakt knows episodes by their own number only. These lead there.
    static func find(_ path: String, _ query: [(String, String)] = [], keys: TrackKeys, client: String, version: String) -> URLRequest {
        var request = look(path, query, client: client, version: version)
        request.setValue("Bearer \(keys.access)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// Reads from the viewer's own account.
    func read(_ path: String, _ query: [(String, String)] = [], keys: TrackKeys, client: String, version: String) -> URLRequest {
        if self == .trakt { return Self.find(path, query, keys: keys, client: client, version: version) }
        let all = query + [("client_id", client), ("app-name", "thor"), ("app-version", version)]
        let tail = all.map { "\($0.0)=\(XtreamClient.escape($0.1))" }.joined(separator: "&")
        var request = URLRequest(url: URL(string: "https://api.simkl.com/\(path)?\(tail)")!, timeoutInterval: 20)
        dress(&request, client, version)
        request.setValue("Bearer \(keys.access)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// What Trakt tells everyone.
    static func look(_ path: String, _ query: [(String, String)] = [], client: String, version: String) -> URLRequest {
        let tail = query.map { "\($0.0)=\(XtreamClient.escape($0.1))" }.joined(separator: "&")
        var request = URLRequest(url: URL(string: "https://api.trakt.tv/\(path)\(tail.isEmpty ? "" : "?" + tail)")!, timeoutInterval: 20)
        TrackService.trakt.dress(&request, client, version)
        return request
    }

    /// Trakt reads some signs as commands, so they are left out of a search.
    static func searchable(_ title: String) -> String {
        title.split { #"+-&|!(){}[]^"~*?:/\"#.contains($0) || $0.isWhitespace }.joined(separator: " ")
    }

    private struct Found: Decodable {
        struct Thing: Decodable {
            struct IDs: Decodable { let trakt: Int }
            let title: String?
            let year: Int?
            let ids: IDs
        }
        let movie: Thing?
        let show: Thing?
        var thing: Thing? { movie ?? show }
    }

    /// The number of the only result for an ID.
    static func looked(up data: Data) -> Int? { (try? JSONDecoder().decode(LossyList<Found>.self, from: data))?.items.lazy.compactMap(\.thing).first?.ids.trakt }

    /// The number of the result with the same name, and the same year give or take one. Rather none than the wrong one.
    static func pick(_ data: Data, for thing: Watched) -> Int? { pick(data, title: thing.title, year: thing.year) }

    static func pick(_ data: Data, title: String, year: Int?) -> Int? {
        let name = Watched.plain(title)
        guard !name.isEmpty, let list = try? JSONDecoder().decode(LossyList<Found>.self, from: data).items else { return nil }
        var seen = Set<Int>()
        let same = list.compactMap(\.thing).filter { $0.title.map(Watched.plain) == name && seen.insert($0.ids.trakt).inserted }
        guard let year else { return same.count == 1 ? same[0].ids.trakt : nil }
        func gap(_ one: Found.Thing) -> Int { one.year.map { abs($0 - year) } ?? 99 }
        return same.filter { gap($0) <= 1 }.min { gap($0) < gap($1) }?.ids.trakt
    }

    static func episode(_ data: Data) -> Int? { (try? JSONDecoder().decode(Found.Thing.self, from: data))?.ids.trakt }

    // MARK: Requests

    private func dress(_ request: inout URLRequest, _ client: String, _ version: String) {
        request.setValue("Thor/\(version)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard self == .trakt else { return }
        request.setValue("2", forHTTPHeaderField: "trakt-api-version")
        request.setValue(client, forHTTPHeaderField: "trakt-api-key")
    }

    private func json(_ address: String, _ body: [String: Any], _ client: String, _ version: String) -> URLRequest {
        var request = URLRequest(url: URL(string: address)!, timeoutInterval: 20)
        request.httpMethod = "POST"
        dress(&request, client, version)
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
        return request
    }

    private func form(_ address: String, _ fields: [(String, String)], _ version: String) -> URLRequest {
        var request = URLRequest(url: URL(string: address)!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("Thor/\(version)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(fields.map { "\($0.0)=\(XtreamClient.escape($0.1))" }.joined(separator: "&").utf8)
        return request
    }

    private struct Bag: Decodable {
        let values: KeyedDecodingContainer<AnyKey>
        init(from decoder: Decoder) throws { values = try decoder.container(keyedBy: AnyKey.self) }
    }

    private static func word(_ data: Data, _ name: String) -> String? { (try? JSONDecoder().decode(Bag.self, from: data))?.values.string(name) }
}
