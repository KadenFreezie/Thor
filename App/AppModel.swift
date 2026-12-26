import SwiftUI
import Security

struct PlayRequest: Identifiable {
    let id = UUID()
    let queue: [Playable]
    let index: Int
    var startAt: Int?
    /// The queue holds channels showing the same thing: if one dies, the next takes over.
    var backups = false
}

enum Page: String { case home, search, favorites, live, sports, series, movies }

/// The glass panel that slides over the right-hand side.
enum Drawer: Equatable {
    case settings
    case categories(Catalogue)
    /// Choosing which categories, and which channels, are shown at all.
    case manage(Catalogue)
    /// Teams and leagues to follow; with a league path, that league's teams.
    case follow(String?)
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
    var group: String? {
        switch self {
        case .movie(let m): return m.group
        case .series(let s): return s.group
        }
    }
}

extension Title {
    /// How favourites store it.
    var playable: Playable {
        switch self {
        case .movie(let m): return m
        case .series(let s):
            return Playable(kind: .series, streamID: s.id, title: s.title, art: s.art, fileExtension: "", rating: s.rating)
        }
    }

    init?(_ item: Playable) {
        switch item.kind {
        case .movie: self = .movie(item)
        case .series: self = .series(Series(id: item.streamID, title: item.title, art: item.art, rating: item.rating))
        case .live, .episode: return nil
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
    private(set) var accounts: [Account]
    private(set) var account: Account?
    private(set) var info: AccountInfo?
    private(set) var library: Library
    private(set) var preferences: Preferences
    var playing: PlayRequest?
    var page = Demo.page ?? .home
    var drawer: Drawer?
    var addingPlaylist = false
    /// The category last opened on each page.
    var category: [Catalogue: String] = [:]

    @ObservationIgnored private var categoryCache: [Catalogue: [Category]] = [:]
    @ObservationIgnored private var channelCache: [String: [Playable]] = [:]
    @ObservationIgnored private var titleCache: [String: [Title]] = [:]
    @ObservationIgnored private var detailCache: [String: TitleDetail] = [:]
    @ObservationIgnored private var hidingChanged = false
    @ObservationIgnored private var finder: (version: String, finder: GameFinder)?
    @ObservationIgnored private var finderTask: (version: String, task: Task<GameFinder?, Never>)?
    @ObservationIgnored private var matchCache: [String: [ChannelMatch]] = [:]
    @ObservationIgnored private var guideFile: GuideFile?
    @ObservationIgnored private var extraFile: GuideFile?
    @ObservationIgnored private var guideCache: [Int: (fetched: Date, programmes: [Programme])] = [:]
    /// Changes whenever cached lists are thrown away, so visible pages reload.
    private(set) var generation = 0
    /// Changes whenever fresh guide data arrives.
    private(set) var guideVersion = 0
    private(set) var guideStatus = "Not loaded yet"

    init() {
        let saved = Demo.isOn ? [Demo.account] : Keychain.load()
        let active = saved.first { $0.id == UserDefaults.standard.string(forKey: "activePlaylist") } ?? saved.first
        accounts = saved
        account = active
        library = Demo.isOn ? Demo.library : Self.stored(Self.libraryKey(active)) ?? Library()
        preferences = Self.stored("preferences") ?? Preferences()
    }

    private static func stored<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func store<T: Encodable>(_ value: T, _ key: String) {
        guard !Demo.isOn, let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Each playlist keeps its own favourites: channel numbers mean nothing to another provider.
    private static func libraryKey(_ account: Account?) -> String { "library|\(account?.id ?? "")" }

    private var client: XtreamClient {
        get throws {
            guard let account else { throw XtreamError.badLogin }
            return makeClient(account)
        }
    }

    private func makeClient(_ account: Account) -> XtreamClient {
        XtreamClient(account: account, session: Demo.isOn ? Demo.session : .shared)
    }

    // MARK: Playlists

    func signIn(_ candidate: Account) async throws {
        let fresh = try await makeClient(candidate).login()
        accounts = accounts.filter { $0.id != candidate.id } + [candidate]
        Keychain.save(accounts)
        use(candidate)
        info = fresh
        addingPlaylist = false
    }

    func use(_ next: Account?) {
        account = next
        info = nil
        library = Self.stored(Self.libraryKey(next)) ?? Library()
        category = [:]
        guideFile = nil
        extraFile = nil
        page = .home
        UserDefaults.standard.set(next?.id, forKey: "activePlaylist")
        clearCaches()
    }

    /// Forgets the playlist in use, with its favourites, and moves to another if there is one.
    func removePlaylist() {
        guard let account else { return }
        UserDefaults.standard.removeObject(forKey: Self.libraryKey(account))
        accounts.removeAll { $0.id == account.id }
        Keychain.save(accounts)
        drawer = nil
        use(accounts.first)
    }

    func refreshInfo() async { info = (try? await client.login()) ?? info }

    func setPreferences(_ edit: (inout Preferences) -> Void) {
        let shift = preferences.guideShift
        edit(&preferences)
        if preferences.guideShift != shift { guideVersion += 1 }
        Self.store(preferences, "preferences")
    }

    func clearCaches() {
        categoryCache = [:]; channelCache = [:]; titleCache = [:]; detailCache = [:]; guideCache = [:]
        generation += 1
    }

    // MARK: Catalogue

    /// The guide group made of the user's own favorite channels.
    static let favoritesGroup = Category(id: "favorites", name: "Favorites")

    /// What the category lists offer: the visible ones, with favorite channels first for live TV.
    func groups(_ section: Catalogue) async throws -> [Category] {
        let visible = try await categories(section).filter { !library.isHidden(section, group: $0.id) }
        let starred = section == .live && library.favourites.contains(where: \.isLive)
        return starred ? [Self.favoritesGroup] + visible : visible
    }

    /// Every category, hidden ones included.
    func categories(_ section: Catalogue) async throws -> [Category] {
        if let hit = categoryCache[section] { return hit }
        let list = try await client.categories(section)
        categoryCache[section] = list
        return list
    }

    /// Visible channels of one group, or of all visible groups.
    func channels(_ category: String?) async throws -> [Playable] {
        if category == Self.favoritesGroup.id { return library.favourites.filter(\.isLive) }
        let key = category ?? "all"
        let list: [Playable]
        if let hit = channelCache[key] { list = hit } else {
            list = try await client.channels(category: category)
            channelCache[key] = list
        }
        let hidden = Set(library.hiddenChannels.map(\.id))
        guard !hidden.isEmpty || category == nil && !library.hiddenGroups.isEmpty else { return list }
        return list.filter { !hidden.contains($0.id) && (category != nil || !library.isHidden(.live, group: $0.group)) }
    }

    func titles(_ section: Catalogue, _ category: String?) async throws -> [Title] {
        let key = "\(section.rawValue)|\(category ?? "all")"
        func visible(_ list: [Title]) -> [Title] {
            category != nil || library.hiddenGroups.isEmpty ? list : list.filter { !library.isHidden(section, group: $0.group) }
        }
        if let hit = titleCache[key] { return visible(hit) }
        let list: [Title]
        if section == .series {
            list = try await client.series(category: category).map(Title.series)
        } else {
            list = try await client.movies(category: category).map(Title.movie)
        }
        titleCache[key] = list
        return visible(list)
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

    // MARK: Hiding

    func setHidden(_ hidden: Bool, _ section: Catalogue, groups: [String]) {
        change { $0.setHidden(hidden, section, groups: groups) }
        if let open = category[section], library.isHidden(section, group: open) { category[section] = nil }
        hidingChanged = true
    }

    func setHidden(_ hidden: Bool, channel: Playable) {
        change { $0.setHidden(hidden, channel: channel) }
        finder = nil
        hidingChanged = true
    }

    /// Called when the panel closes, so pages reload once rather than after every switch.
    func applyHiding() {
        guard hidingChanged else { return }
        hidingChanged = false
        finder = nil
        generation += 1
    }

    // MARK: Sports

    /// The user's channels that carry a game, best first.
    func channels(for game: Game) async -> [ChannelMatch] {
        let version = "\(generation)|\(guideVersion)"
        if finder?.version != version {
            let task: Task<GameFinder?, Never>
            if let running = finderTask, running.version == version { task = running.task } else {
                let all = (try? await channels(nil)) ?? []
                let guide = guideFile
                task = Task.detached(priority: .utility) { all.isEmpty ? nil : GameFinder(channels: all, guide: guide) }
                finderTask = (version, task)
            }
            guard let built = await task.value else { return [] }
            finder = (version, built)
            matchCache = [:]
        }
        if let hit = matchCache[game.id] { return hit }
        guard let search = finder?.finder else { return [] }
        let liked = Set(library.favourites.map(\.id))
        let found = await Task.detached(priority: .utility) { search.channels(for: game, favourites: liked) }.value
        matchCache[game.id] = found
        return found
    }

    /// Plays one of a game's channels, with the others standing by.
    func watch(_ matches: [ChannelMatch], from match: ChannelMatch) {
        // Start with the chosen one, then the rest in order.
        let queue = [match.channel] + matches.filter { $0.id != match.id }.map(\.channel)
        playing = PlayRequest(queue: queue, index: 0, backups: true)
    }

    // MARK: Guide

    /// The provider's guide file first, then the channel's own listing, then the extra guide link.
    func guide(_ channel: Playable) async -> [Programme] {
        let now = Date(), shift = preferences.guideShift
        func usable(_ list: [Programme]?) -> [Programme]? {
            guard let list, list.contains(where: { $0.end > now }) else { return nil }
            return shift == 0 ? list : list.map { $0.shifted(hours: shift) }
        }
        if let hit = usable(guideFile?.programmes(id: channel.guideID, name: channel.title)) { return hit }
        var listing = guideCache[channel.streamID].flatMap { now.timeIntervalSince($0.fetched) < 900 ? $0.programmes : nil }
        if listing == nil {
            listing = try? await client.guide(channel: channel.streamID, limit: 40)
            // Remember empty answers too, so a channel without a guide is asked once, not on every pass.
            if let listing { guideCache[channel.streamID] = (now, listing) }
        }
        return usable(listing) ?? usable(extraFile?.programmes(id: channel.guideID, name: channel.title)) ?? []
    }

    func loadGuide(force: Bool = false) async {
        guard let account else { return }
        guard !Demo.isOn else { guideStatus = "Updated just now"; return }
        guideStatus = "Updating…"
        let result = await GuideLoader.load(makeClient(account), extra: preferences.extraGuide, force: force)
        guard self.account?.id == account.id else { return }
        guideFile = result.provider
        extraFile = result.extra
        guideCache = [:]
        guideVersion += 1
        let count = (result.provider?.channels.count ?? 0) + (result.extra?.channels.count ?? 0)
        guideStatus = count > 0
            ? "Updated \(Date().formatted(date: .omitted, time: .shortened)) · \(count) channels"
            : "No guide file from your provider. Asking channel by channel."
    }

    func streamURL(_ item: Playable, attempt: Int) -> URL? {
        try? client.streamURL(item, attempt: attempt, format: preferences.format)
    }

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
        Self.store(next, Self.libraryKey(account))
    }
}

/// Logins live in the keychain, not in preferences.
enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "OdinTV",
        kSecAttrAccount as String: "xtream",
    ]

    static func load() -> [Account] {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return [] }
        return (try? JSONDecoder().decode([Account].self, from: data)) ?? []
    }

    static func save(_ accounts: [Account]) {
        SecItemDelete(query as CFDictionary)
        guard !accounts.isEmpty, !Demo.isOn, let data = try? JSONEncoder().encode(accounts) else { return }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }
}
