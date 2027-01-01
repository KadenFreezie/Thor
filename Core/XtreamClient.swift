import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum XtreamError: LocalizedError, Equatable {
    case badLogin
    /// Thor is used with a Jellyfin server alone.
    case noProvider
    case inactive(String)
    case unreachable(String)
    case http(Int)
    case notXtream
    case notM3U

    var errorDescription: String? {
        switch self {
        case .badLogin: return "The provider rejected that username or password."
        case .noProvider: return "There is no TV provider yet. Add one in Settings > Connections."
        case .inactive(let status): return "The provider says this account is \(status.lowercased())."
        case .unreachable(let why): return "Can't reach the server. \(why)"
        case .http(let code): return "The server answered with error \(code)."
        case .notXtream: return "That server answered, but not with Xtream data. Check the address and port."
        case .notM3U: return "That link didn't hold a channel list."
        }
    }
}

struct XtreamClient: TVProvider {
    let account: Account
    var session: URLSession = .shared
    /// Seconds to wait for an answer.
    var patience: TimeInterval = 45

    // MARK: URLs

    func apiURL(_ action: String? = nil, _ params: [String: String] = [:]) -> URL? {
        var items = [("username", account.username), ("password", account.password)]
        if let action { items.append(("action", action)) }
        items += params.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        let query = items.map { "\($0.0)=\(Self.escape($0.1))" }.joined(separator: "&")
        return URL(string: "\(account.server)/player_api.php?\(query)")
    }

    /// On automatic, `attempt` alternates live channels between MPEG-TS and HLS, so a retry also tries the other format.
    func streamURL(_ item: Playable, attempt: Int = 0, format: StreamFormat = .automatic) -> URL? {
        let folder: String
        let ext: String
        switch item.kind {
        case .live:
            folder = "live"
            switch format {
            case .automatic: ext = attempt % 2 == 0 ? "ts" : "m3u8"
            case .ts: ext = "ts"
            case .hls: ext = "m3u8"
            }
        case .movie: folder = "movie"; ext = item.fileExtension
        case .episode: folder = "series"; ext = item.fileExtension
        case .series: return nil
        }
        let user = Self.escape(account.username), pass = Self.escape(account.password)
        return URL(string: "\(account.server)/\(folder)/\(user)/\(pass)/\(item.streamID).\(Self.escape(ext))")
    }

    static func escape(_ s: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    // MARK: Calls

    func login() async throws -> AccountInfo {
        let info: AccountInfo = try await get(nil)
        guard info.authorized else { throw XtreamError.badLogin }
        guard ["active", "trial"].contains(info.status.lowercased()) else { throw XtreamError.inactive(info.status) }
        return info
    }

    func categories(_ section: Catalogue) async throws -> [Category] {
        let action: String
        switch section {
        case .live: action = "get_live_categories"
        case .movies: action = "get_vod_categories"
        case .series: action = "get_series_categories"
        }
        let list: LossyList<Category> = try await get(action)
        return list.items
    }

    /// Pass nil to fetch every channel (used by search).
    func channels(category: String?) async throws -> [Playable] {
        let list: LossyList<LiveRow> = try await get("get_live_streams", filter(category))
        return list.items.map(\.playable)
    }

    func movies(category: String?) async throws -> [Playable] {
        let list: LossyList<MovieRow> = try await get("get_vod_streams", filter(category))
        return list.items.map(\.playable)
    }

    func series(category: String?) async throws -> [Series] {
        let list: LossyList<Series> = try await get("get_series", filter(category))
        return list.items
    }

    func movieDetail(_ id: Int) async throws -> MovieDetail {
        try await get("get_vod_info", ["vod_id": String(id)])
    }

    func seriesDetail(_ id: Int) async throws -> SeriesDetail {
        try await get("get_series_info", ["series_id": String(id)])
    }

    func guide(channel id: Int, limit: Int = 10) async throws -> [Programme] {
        let r: EPGResponse = try await get("get_short_epg", ["stream_id": String(id), "limit": String(limit)])
        return r.programmes
    }

    /// Everything the provider still knows about a channel, what is over included.
    func past(_ channel: Playable) async throws -> [Programme] {
        let r: EPGResponse = try await get("get_simple_data_table", ["stream_id": String(channel.streamID)])
        return r.programmes
    }

    /// The provider's whole guide in one file.
    var guideFileURL: URL? {
        URL(string: "\(account.server)/xmltv.php?username=\(Self.escape(account.username))&password=\(Self.escape(account.password))")
    }

    func guideFiles() async -> [URL] { [guideFileURL].compactMap { $0 } }

    /// Downloads straight to disk: guide files run to a hundred megabytes and more.
    static func download(_ url: URL, to destination: URL, _ session: URLSession) async throws {
        var request = URLRequest(url: url, timeoutInterval: 180)
        request.setValue(Agent.current, forHTTPHeaderField: "User-Agent")
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            session.downloadTask(with: request) { file, response, error in
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if let error { done.resume(throwing: XtreamError.unreachable(explain(error))); return }
                guard let file, (200..<300).contains(code) else { done.resume(throwing: XtreamError.http(code)); return }
                do {
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.moveItem(at: file, to: destination)
                    done.resume()
                } catch { done.resume(throwing: error) }
            }.resume()
        }
    }

    private func filter(_ category: String?) -> [String: String] {
        category.map { ["category_id": $0] } ?? [:]
    }

    private func get<T: Decodable>(_ action: String?, _ params: [String: String] = [:]) async throws -> T {
        guard let url = apiURL(action, params) else { throw XtreamError.unreachable("The address isn't valid.") }
        var request = URLRequest(url: url, timeoutInterval: patience)
        request.setValue(Agent.current, forHTTPHeaderField: "User-Agent")
        let (data, code) = try await Self.load(request, session)
        guard !Task.isCancelled else { throw CancellationError() }
        if code == 401 || code == 403 { throw XtreamError.badLogin }
        guard (200..<300).contains(code) else { throw XtreamError.http(code) }
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw XtreamError.notXtream }
    }

    static func load(_ request: URLRequest, _ session: URLSession) async throws -> (Data, Int) {
        let call = Call()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                call.start(session.dataTask(with: request) { data, response, error in
                    if let error {
                        // Never surface the URL: it contains the password.
                        done.resume(throwing: call.isOver ? CancellationError() : XtreamError.unreachable(explain(error)))
                    } else {
                        done.resume(returning: (data ?? Data(), (response as? HTTPURLResponse)?.statusCode ?? 0))
                    }
                })
            }
        } onCancel: { call.end() }
    }

    /// One request, which ends early when nobody is waiting for it any more: a row that scrolled by, or a page that was left.
    /// Many providers answer only a few at a time, so the ones nobody wants would hold up the others.
    private final class Call: @unchecked Sendable {
        private let lock = NSLock()
        private var task: URLSessionDataTask?
        private var over = false

        var isOver: Bool { lock.lock(); defer { lock.unlock() }; return over }

        func start(_ new: URLSessionDataTask) {
            lock.lock()
            task = new
            let ended = over
            lock.unlock()
            new.resume()
            if ended { new.cancel() }
        }

        func end() {
            lock.lock()
            over = true
            let running = task
            lock.unlock()
            running?.cancel()
        }
    }

    static func explain(_ error: Error) -> String {
        switch (error as? URLError)?.code {
        case .cannotFindHost?, .dnsLookupFailed?: return "That address doesn't exist."
        case .cannotConnectToHost?: return "Nothing is listening there. Check the port."
        case .timedOut?: return "It took too long to answer."
        case .notConnectedToInternet?: return "This Apple TV is offline."
        case .secureConnectionFailed?, .serverCertificateUntrusted?: return "The secure connection failed. Try http:// instead."
        default: return "The connection failed."
        }
    }
}
