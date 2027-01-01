import Foundation

/// A subtitle file an add-on has.
struct AddonText: Equatable, Sendable {
    let id: String
    let address: String
    let language: String?
    /// What to call it instead of the language.
    let label: String?
}

/// Every kind of stream there is, so that none of them is passed over in silence.
enum AddonPlay: Equatable, Sendable {
    /// Something a player opens: a file, HLS, DASH, RTMP or FTP.
    case web(URL)
    case youtube(String)
    /// A page for a browser, which Apple TV has none of.
    case page(URL)
    /// A link into another app.
    case app(URL)
    /// A link to a title or a search, which Thor follows itself.
    case title(type: String, id: String, video: String?)
    case search(String)
    /// A list of what usenet holds, with the servers to fetch it from.
    case usenet(nzb: String, servers: [String])
    /// A film packed into one or several archive files.
    case archive
    /// Thor has no torrent engine.
    case torrent
    case unknown
}

struct AddonStream: Equatable, Sendable {
    /// Often the sharpness and who found it.
    let name: String?
    /// More about it, line by line.
    let about: String?
    let play: AddonPlay
    /// What the server wants to hear, names in small letters.
    var headers: [String: String] = [:]
    /// The same for releases that belong together, so the next episode can be of the same kind.
    var family: String?
    var fileName: String?
    var bytes: Int?
    /// For finding subtitles that fit.
    var hash: String?
    /// Countries it is meant for, as three letters. Empty for all.
    var countries: [String] = []
    var texts: [AddonText] = []

    /// The streams of an answer. Rows that hold nothing to open are still there, as `.unknown`.
    static func read(_ data: Data) -> [AddonStream] {
        guard let page = AddonJSON.object(data) else { return [] }
        return rows(page, "streams")
    }

    static func texts(_ data: Data) -> [AddonText] {
        guard let page = AddonJSON.object(data) else { return [] }
        return page.list("subtitles", of: TextRow.self).map(\.text)
    }

    static func rows(_ c: KeyedDecodingContainer<AnyKey>, _ name: String) -> [AddonStream] {
        c.list(name, of: Row.self).map(\.stream)
    }

    /// Those that can be listed, and how many torrents were left out.
    static func offered(_ all: [AddonStream]) -> (streams: [AddonStream], torrents: Int) {
        let kept = all.filter { $0.play != .torrent }
        return (kept, all.count - kept.count)
    }

    /// What to say in place of a list with nothing in it.
    static func nothing(from addon: String, _ all: [AddonStream]) -> String? {
        let offered = offered(all)
        guard offered.streams.isEmpty else { return nil }
        if offered.torrents > 0 { return "\(addon) only found torrents. Set up a debrid service in it to play them." }
        return "\(addon) has nothing for this."
    }

    private struct TextRow: Decodable {
        let text: AddonText
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let url = c.string("url") else { throw AddonJSON.Skip() }
            text = AddonText(id: c.string("id") ?? url, address: url, language: c.string("lang"), label: c.string("label"))
        }
    }

    private struct Row: Decodable {
        let stream: AddonStream

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            let hints = c.object("behaviorHints")
            var headers: [String: String] = [:]
            if let sent = hints?.object("proxyHeaders")?.object("request") {
                for key in sent.allKeys { headers[key.stringValue.lowercased()] = sent.string(key.stringValue) }
            }
            var one = AddonStream(name: c.string("name"), about: c.string("description", "title"), play: Self.play(c))
            one.headers = headers
            one.family = hints?.string("bingeGroup")
            one.fileName = hints?.string("filename")
            one.bytes = hints?.int("videoSize")
            one.hash = hints?.string("videoHash")
            one.countries = (hints?.words("countryWhitelist") ?? []).map { $0.lowercased() }
            one.texts = c.list("subtitles", of: TextRow.self).map(\.text)
            stream = one
        }

        /// A direct address comes first: debrid add-ons may name the torrent it came from as well.
        private static func play(_ c: KeyedDecodingContainer<AnyKey>) -> AddonPlay {
            if let text = c.string("url") { return address(text) }
            if let id = c.string("ytId") { return .youtube(id) }
            if let nzb = c.string("nzbUrl") { return .usenet(nzb: nzb, servers: c.words("servers")) }
            if ["rarUrls", "zipUrls", "7zipUrls", "tgzUrls", "tarUrls"].contains(where: { c.contains(AnyKey($0)) }) { return .archive }
            if c.string("infoHash") != nil { return .torrent }
            if let text = c.string("externalUrl") { return external(text) }
            return .unknown
        }

        private static func url(_ text: String) -> URL? {
            // Some add-ons leave spaces and the like in their addresses.
            URL(string: text) ?? text.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:))
        }

        private static func address(_ text: String) -> AddonPlay {
            if text.lowercased().hasPrefix("magnet:") { return .torrent }
            guard let url = url(text), let scheme = url.scheme?.lowercased() else { return .unknown }
            return ["http", "https", "rtmp", "rtmps", "rtsp", "ftp", "ftps", "udp", "rtp"].contains(scheme) ? .web(url) : .unknown
        }

        private static func external(_ text: String) -> AddonPlay {
            if text.lowercased().hasPrefix("magnet:") { return .torrent }
            guard let url = url(text), let scheme = url.scheme?.lowercased() else { return .unknown }
            if scheme == "http" || scheme == "https" { return .page(url) }
            guard scheme == "stremio" else { return .app(url) }
            let path = url.pathComponents.filter { $0 != "/" }
            if path.first == "detail", path.count >= 3 { return .title(type: path[1], id: path[2], video: path.count > 3 ? path[3] : nil) }
            if path.first == "search", let words = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "search" })?.value {
                return .search(words)
            }
            return .unknown
        }
    }
}
