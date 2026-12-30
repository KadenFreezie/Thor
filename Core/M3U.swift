import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What a source of channels has to be able to do: an Xtream login, or a plain M3U link.
protocol TVProvider {
    func login() async throws -> AccountInfo
    func categories(_ section: Catalogue) async throws -> [Category]
    /// Pass nil for every category, as search does.
    func channels(category: String?) async throws -> [Playable]
    func movies(category: String?) async throws -> [Playable]
    func series(category: String?) async throws -> [Series]
    func movieDetail(_ id: Int) async throws -> MovieDetail
    func seriesDetail(_ id: Int) async throws -> SeriesDetail
    func guide(channel id: Int, limit: Int) async throws -> [Programme]
    /// What was on a channel. Empty where only the guide file knows.
    func past(_ channel: Playable) async throws -> [Programme]
    func guideFiles() async -> [URL]
    func streamURL(_ item: Playable, attempt: Int, format: StreamFormat) -> URL?
}

extension TVProvider {
    func past(_ channel: Playable) async throws -> [Programme] { [] }
}

extension URL {
    /// A stream that comes as a list of short pieces. Some addresses end in "/.m3u8", which has no pathExtension.
    var isPieces: Bool { path.lowercased().hasSuffix(".m3u8") }
}

/// A channel list in a text file: a line about each channel, and its address on the next.
struct M3UList {
    private(set) var channels: [Playable] = []
    private(set) var movies: [Playable] = []
    /// Where the list says its guide is.
    private(set) var guides: [URL] = []
    private(set) var channelGroups: [Category] = []
    private(set) var movieGroups: [Category] = []

    /// Made once, not for every line of a list that can have hundreds of thousands.
    private static let blank = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}"))

    private static let films: Set<String> = ["mp4", "mkv", "avi", "mov", "m4v", "wmv", "mpg", "mpeg", "webm"]

    init(_ data: Data) {
        var seen: [Int: Int] = [:]
        var groups: Set<String> = [], filmGroups: Set<String> = []
        var info: (name: String, marks: [String: String])?
        var extraGroup: String?
        var head: [String: String] = [:]
        for raw in data.split(whereSeparator: { $0 == 10 || $0 == 13 }) {
            let line = String(decoding: raw, as: UTF8.self).trimmingCharacters(in: Self.blank)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXTINF:") {
                info = Self.read(line)
                extraGroup = nil
            } else if line.hasPrefix("#EXTGRP:") {
                extraGroup = String(line.dropFirst(8)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("#EXTM3U") {
                let marks = Self.read(line).marks
                head = marks
                let links = [marks["x-tvg-url"], marks["url-tvg"], marks["tvg-url"]].compactMap { $0 }.flatMap { $0.split(separator: ",") }
                for link in links {
                    if let url = Self.address(link.trimmingCharacters(in: .whitespaces)), !guides.contains(url) { guides.append(url) }
                }
            } else if !line.hasPrefix("#") {
                defer { info = nil; extraGroup = nil }
                guard let url = Self.address(line) else { continue }
                let marks = info?.marks ?? [:]
                func mark(_ name: String) -> String? { marks[name].flatMap { $0.isEmpty ? nil : $0 } }
                let name = info.flatMap { $0.name.isEmpty ? nil : $0.name } ?? mark("tvg-name") ?? url.deletingPathExtension().lastPathComponent
                // Some lists put a channel in several groups at once.
                let group = (mark("group-title") ?? extraGroup)?.split(separator: ";").first.map(String.init) ?? "Other"
                let ending = url.pathExtension.lowercased(), film = Self.films.contains(ending)
                // Addresses often carry a key that changes, so a channel is known by its name. Copies are counted.
                let base = Self.number("\(film ? "film" : "live")|\(mark("tvg-id") ?? "")|\(name)|\(group)")
                let copy = seen[base, default: 0]
                seen[base] = copy + 1
                let id = copy == 0 ? base : Self.number("\(base)|\(copy)")
                let kept = film ? nil : CatchUp.marks(marks, head)
                let item = Playable(kind: film ? .movie : .live, streamID: id, title: name, subtitle: nil, art: mark("tvg-logo"),
                                    fileExtension: ending, rating: nil, guideID: mark("tvg-id"), group: group, link: url.absoluteString,
                                    archive: kept?.days, catchup: kept?.way)
                if film {
                    movies.append(item)
                    if filmGroups.insert(group).inserted { movieGroups.append(Category(id: group, name: group)) }
                } else {
                    channels.append(item)
                    if groups.insert(group).inserted { channelGroups.append(Category(id: group, name: group)) }
                }
            }
        }
    }

    /// `#EXTINF:-1 tvg-id="a" group-title="News, US",The name, with a comma`
    private static func read(_ line: String) -> (name: String, marks: [String: String]) {
        var marks: [String: String] = [:], quote: Character?, name = ""
        var key = "", value = "", inValue = false
        var at = line.startIndex
        while at < line.endIndex {
            let c = line[at]
            if let open = quote {
                if c == open { marks[key.lowercased()] = value; quote = nil; key = ""; value = ""; inValue = false } else { value.append(c) }
            } else if inValue {
                if c == "\"" || c == "'" { quote = c } else { inValue = false; key = ""; continue }
            } else if c == "," {
                name = line[line.index(after: at)...].trimmingCharacters(in: .whitespaces)
                break
            } else if c == "=" { inValue = true } else if c == " " { key = "" } else { key.append(c) }
            at = line.index(after: at)
        }
        return (name, marks)
    }

    private static func address(_ text: String) -> URL? {
        guard let url = URL(string: text) ?? text.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init),
              let scheme = url.scheme?.lowercased(), ["http", "https", "rtmp", "rtsp", "udp", "rtp", "mms"].contains(scheme) else { return nil }
        return url
    }

    /// The same number for the same text on every start, small enough for any number format.
    private static func number(_ text: String) -> Int {
        Int((UInt64(Backup.fingerprint(text), radix: 16) ?? 0) & 0x1F_FFFF_FFFF_FFFF)
    }
}

/// Keeps the lists that were read, so that every question about one doesn't fetch it again.
actor M3UShelf {
    static let shared = M3UShelf()
    private var lists: [String: Task<M3UList, Error>] = [:]

    func list(_ link: String, session: URLSession) async throws -> M3UList {
        if let running = lists[link] { return try await running.value }
        let task = Task { try await Self.fetch(link, session) }
        lists[link] = task
        do { return try await task.value } catch {
            // Try again next time.
            lists[link] = nil
            throw error
        }
    }

    func forget() { lists = [:] }

    private static func fetch(_ link: String, _ session: URLSession) async throws -> M3UList {
        guard let url = URL(string: link) else { throw XtreamError.unreachable("The address isn't valid.") }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.setValue(Agent.current, forHTTPHeaderField: "User-Agent")
        let (data, code) = try await XtreamClient.load(request, session)
        guard (200..<300).contains(code) else { throw XtreamError.http(code) }
        let list = M3UList(data)
        guard !list.channels.isEmpty || !list.movies.isEmpty else { throw XtreamError.notM3U }
        return list
    }
}

struct M3UProvider: TVProvider {
    let account: Account
    var session: URLSession = .shared

    private func list() async throws -> M3UList { try await M3UShelf.shared.list(account.server, session: session) }

    func login() async throws -> AccountInfo {
        _ = try await list()
        return AccountInfo(status: "Active")
    }

    func categories(_ section: Catalogue) async throws -> [Category] {
        switch section {
        case .live: return try await list().channelGroups
        case .movies: return try await list().movieGroups
        case .series: return []
        }
    }

    func channels(category: String?) async throws -> [Playable] { try await list().channels.filter { category == nil || $0.group == category } }
    func movies(category: String?) async throws -> [Playable] { try await list().movies.filter { category == nil || $0.group == category } }
    func series(category: String?) async throws -> [Series] { [] }
    // A list holds nothing beyond the name and the picture.
    func movieDetail(_ id: Int) async throws -> MovieDetail { MovieDetail() }
    func seriesDetail(_ id: Int) async throws -> SeriesDetail { throw XtreamError.http(404) }
    func guide(channel id: Int, limit: Int) async throws -> [Programme] { [] }
    func guideFiles() async -> [URL] { (try? await list().guides) ?? [] }
    func streamURL(_ item: Playable, attempt: Int, format: StreamFormat) -> URL? { item.link.flatMap(URL.init) }
}
