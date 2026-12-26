import SwiftUI
import Security

struct PlayRequest: Identifiable {
    let id = UUID()
    let queue: [Playable]
    let index: Int
    var startAt: Int?
}

/// A film or a series, as shown on shelves, in the hero and on the details page.
enum Title: Hashable, Identifiable {
    case movie(Playable)
    case series(Series)

    var id: String {
        switch self {
        case .movie(let m): return m.id
        case .series(let s): return "series-\(s.id)"
        }
    }
    var name: String {
        switch self {
        case .movie(let m): return m.title
        case .series(let s): return s.title
        }
    }
    var art: String? {
        switch self {
        case .movie(let m): return m.art
        case .series(let s): return s.art
        }
    }
    var rating: String? {
        switch self {
        case .movie(let m): return m.rating
        case .series(let s): return s.rating
        }
    }
}

struct TitleDetail {
    var plot: String?
    var genre: String?
    var cast: String?
    var duration: String?
    var year: String?
    var backdrop: String?
    var seasons: [Season] = []
}

@MainActor @Observable
final class AppModel {
    private(set) var account: Account?
    private(set) var info: AccountInfo?
    private(set) var library: Library
    var playing: PlayRequest?

    @ObservationIgnored private var categoryCache: [Catalogue: [Category]] = [:]
    @ObservationIgnored private var channelCache: [String: [Playable]] = [:]
    @ObservationIgnored private var titleCache: [String: [Title]] = [:]
    @ObservationIgnored private var detailCache: [String: TitleDetail] = [:]
    /// Changes whenever cached lists are thrown away, so visible pages reload.
    private(set) var generation = 0

    private static let libraryKey = "library"

    init() {
        library = UserDefaults.standard.data(forKey: Self.libraryKey)
            .flatMap { try? JSONDecoder().decode(Library.self, from: $0) } ?? Library()
        account = Demo.isOn ? Demo.account : Keychain.load()
        if Demo.isOn { library = Demo.library }
    }

    private var client: XtreamClient {
        get throws {
            guard let account else { throw XtreamError.badLogin }
            return makeClient(account)
        }
    }

    private func makeClient(_ account: Account) -> XtreamClient {
        XtreamClient(account: account, session: Demo.isOn ? Demo.session : .shared)
    }

    // MARK: Account

    func signIn(_ candidate: Account) async throws {
        info = try await makeClient(candidate).login()
        Keychain.save(candidate)
        clearCaches()
        account = candidate
    }

    func refreshInfo() async { info = (try? await client.login()) ?? info }

    func signOut() {
        Keychain.delete()
        account = nil
        info = nil
        change { $0 = Library() }
        clearCaches()
    }

    func clearCaches() {
        categoryCache = [:]; channelCache = [:]; titleCache = [:]; detailCache = [:]
        generation += 1
    }

    // MARK: Catalogue

    func categories(_ section: Catalogue) async throws -> [Category] {
        if let hit = categoryCache[section] { return hit }
        let list = try await client.categories(section)
        categoryCache[section] = list
        return list
    }

    func channels(_ category: String?) async throws -> [Playable] {
        let key = category ?? "all"
        if let hit = channelCache[key] { return hit }
        let list = try await client.channels(category: category)
        channelCache[key] = list
        return list
    }

    func titles(_ section: Catalogue, _ category: String?) async throws -> [Title] {
        let key = "\(section.rawValue)|\(category ?? "all")"
        if let hit = titleCache[key] { return hit }
        let list: [Title]
        if section == .series {
            list = try await client.series(category: category).map(Title.series)
        } else {
            list = try await client.movies(category: category).map(Title.movie)
        }
        titleCache[key] = list
        return list
    }

    func detail(_ title: Title) async throws -> TitleDetail {
        if let hit = detailCache[title.id] { return hit }
        let result: TitleDetail
        switch title {
        case .movie(let movie):
            let d = try await client.movieDetail(movie.streamID)
            result = TitleDetail(plot: d.plot, genre: d.genre, cast: d.cast, duration: d.duration,
                                 year: d.released.map { String($0.prefix(4)) }, backdrop: d.backdrop)
        case .series(let series):
            let d = try await client.seriesDetail(series.id)
            result = TitleDetail(plot: d.plot ?? series.plot, genre: d.genre, cast: d.cast,
                                 backdrop: d.backdrop, seasons: d.seasons)
        }
        detailCache[title.id] = result
        return result
    }

    func guide(_ channel: Playable) async -> [Programme] {
        (try? await client.guide(channel: channel.streamID)) ?? []
    }

    func streamURL(_ item: Playable, attempt: Int) -> URL? { try? client.streamURL(item, attempt: attempt) }

    // MARK: Playing

    func play(_ queue: [Playable], at index: Int, fromStart: Bool = false) {
        guard queue.indices.contains(index) else { return }
        playing = PlayRequest(queue: queue, index: index,
                              startAt: fromStart ? nil : library.resumeSeconds(queue[index]))
    }

    func play(_ item: Playable, fromStart: Bool = false) { play([item], at: 0, fromStart: fromStart) }

    // MARK: Library

    func toggleFavourite(_ item: Playable) { change { $0.toggleFavourite(item) } }
    func watched(_ channel: Playable) { change { $0.watched(channel: channel) } }
    func forget(_ item: Playable) { change { $0.forget(item) } }
    func progress(_ item: Playable, seconds: Int, duration: Int) {
        change { $0.progress(item, seconds: seconds, duration: duration) }
    }

    private func change(_ edit: (inout Library) -> Void) {
        var next = library
        edit(&next)
        guard next != library else { return }
        library = next
        guard !Demo.isOn, let data = try? JSONEncoder().encode(next) else { return }
        UserDefaults.standard.set(data, forKey: Self.libraryKey)
    }
}

/// The login lives in the keychain, not in preferences.
enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "CouchTV",
        kSecAttrAccount as String: "xtream",
    ]

    static func load() -> Account? {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(Account.self, from: data)
    }

    static func save(_ account: Account) {
        delete()
        guard let data = try? JSONEncoder().encode(account) else { return }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}
