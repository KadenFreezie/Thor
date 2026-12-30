import SwiftUI

/// What is on the screen in the player, and the list to step through: channels, or the episodes of a show.
struct PhoneWatching: Identifiable {
    let item: Playable
    var list: [Playable] = []
    var fromStart = false
    var id: String { item.id }
}

@MainActor @Observable
final class PhoneModel {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"

    let account: Account
    private let provider: TVProvider
    var groups: [Category] = []
    /// Copies of a channel as one entry, as on the Apple TV.
    var channels: [Playable] = []
    private var every: [Playable] = []
    var movies: [Playable] = []
    var series: [Series] = []
    private var movieGroups: [Category] = []
    private var seriesGroups: [Category] = []
    var problem: String?
    var loaded = false
    var watching: PhoneWatching?
    /// Favorites, recent channels and where films were left, kept the way the Apple TV keeps them.
    var library: Library { didSet { Self.save(library, key) } }
    var preferences: Preferences { didSet { Self.save(preferences, "preferences") } }
    let sports = SportsModel()
    /// The viewer's own Jellyfin server, whose movies and shows then stand in place of the provider's.
    let jelly = JellyfinHome()
    private var shelf: JellyfinHome.Shelf?
    var jellyProblem: String?
    private var file: GuideFile?
    private var short: [String: [Programme]] = [:]
    @ObservationIgnored private var finder: GameFinder?
    private var key: String { "library|\(account.id)" }

    init(account: Account) {
        self.account = account
        provider = account.provider
        library = Self.read("library|\(account.id)") ?? Library()
        preferences = Self.read("preferences") ?? Preferences()
        sports.use(profile: Household.first, samples: account.server == Account.demo)
        jelly.changed = { [weak self] in Task { await self?.loadJelly() } }
        jelly.attach(jelly.links[Household.first])
    }

    private static func read<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func save<T: Encodable>(_ value: T, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    var tint: Color {
        let one = Accent.named(preferences.accent)
        return Color(red: one.red, green: one.green, blue: one.blue)
    }
    /// What reads on top of it.
    var onTint: Color { Accent.named(preferences.accent).darkWords ? .black : .white }

    // MARK: Loading

    func load() async {
        do {
            problem = nil
            groups = try await provider.categories(.live)
            every = try await provider.channels(category: nil)
            channels = ChannelFold.fold(every).map(\.shown)
            loaded = true
        } catch {
            problem = error.localizedDescription
            return
        }
        await loadJelly()
        // Not every provider has films or shows.
        movies = (try? await provider.movies(category: nil)) ?? []
        movieGroups = (try? await provider.categories(.movies)) ?? []
        series = (try? await provider.series(category: nil)) ?? []
        seriesGroups = (try? await provider.categories(.series)) ?? []
        if account.isList { await readGuide() }
    }

    func loadJelly() async {
        guard jelly.login != nil else { shelf = nil; jellyProblem = nil; return }
        do {
            shelf = try await jelly.lists()
            jellyProblem = nil
        } catch is CancellationError {
        } catch {
            jellyProblem = error.localizedDescription
        }
    }

    // MARK: Channels

    func channels(in group: String?) -> [Playable] {
        guard let group else { return library.favourites.filter(\.isLive) }
        return channels.filter { $0.group == group || $0.also?.contains(group) == true }
    }

    /// What is on and what comes after.
    func guide(_ channel: Playable, count: Int = 2) -> [Programme] {
        let all = account.isList ? file?.programmes(id: channel.guideID, name: channel.title) ?? [] : short[channel.id] ?? []
        return Array(all.filter { $0.end > Date() }.prefix(count))
    }

    /// An Xtream server is asked channel by channel, as each comes into view.
    func askGuide(_ channel: Playable) async {
        guard channel.isLive, !account.isList, guide(channel).isEmpty else { return }
        if let found = try? await provider.guide(channel: channel.streamID, limit: 12) { short[channel.id] = found }
    }

    private func readGuide() async {
        guard file == nil, let url = await provider.guideFiles().first else { return }
        file = await Task.detached { () -> GuideFile? in
            let new = FileManager.default.temporaryDirectory.appendingPathComponent("guide.xml")
            guard (try? await XtreamClient.download(url, to: new, .shared)) != nil,
                  var data = try? Data(contentsOf: new, options: .mappedIfSafe) else { return nil }
            if let body = GuideFile.gzipBody(data), let open = try? (body as NSData).decompressed(using: .zlib) { data = open as Data }
            return GuideFile(data: data, window: Date().addingTimeInterval(-3600)...Date().addingTimeInterval(43200))
        }.value
    }

    /// The user's channels that carry a game, best first.
    func channels(for game: Game) async -> [ChannelMatch] {
        if finder == nil {
            await readGuide()
            let all = every, guide = file
            guard !all.isEmpty else { return [] }
            finder = await Task.detached { GameFinder(channels: all, guide: guide) }.value
        }
        guard let finder else { return [] }
        let liked = Set(library.favourites.map(\.id))
        return await Task.detached { finder.channels(for: game, favourites: liked) }.value
    }

    // MARK: Movies and shows

    var hasTitles: Bool { jelly.login != nil || !movies.isEmpty || !series.isEmpty }

    func titles(_ section: Catalogue) -> [Title] {
        if jelly.login != nil { return shelf?.titles[section] ?? [] }
        return section == .movies ? movies.map(Title.movie) : series.map(Title.series)
    }

    /// The categories with what is in them, in the provider's or the server's order.
    func shelves(_ section: Catalogue) -> [(group: Category, titles: [Title])] {
        let all = titles(section)
        let byGroup: [String: [Title]]
        let order: [Category]
        if jelly.login != nil {
            let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            byGroup = (shelf?.members ?? [:]).mapValues { $0.compactMap { byID[$0] } }
            order = shelf?.groups[section] ?? []
        } else {
            byGroup = Dictionary(grouping: all, by: { $0.group ?? "" })
            order = section == .movies ? movieGroups : seriesGroups
        }
        return order.compactMap { group -> (group: Category, titles: [Title])? in
            guard let list = byGroup[group.id], !list.isEmpty else { return nil }
            return (group: group, titles: list)
        }
    }

    /// The newest with a picture, for Home's big picture.
    var newest: [Title] {
        if jelly.login != nil { return Array(titles(.movies).prefix(4) + titles(.series).prefix(4)) }
        return Array(movies.filter { $0.art != nil }.sorted { ($0.added ?? 0) > ($1.added ?? 0) }.prefix(8)).map(Title.movie)
    }

    func glance(_ title: Title) -> TitleGlance? { jelly.login == nil ? nil : jelly.glance(title) }

    func detail(_ title: Title) async throws -> TitleDetail {
        if title.playable.remote != nil { return try await jelly.detail(title).detail }
        switch title {
        case .movie(let movie):
            let d = try await provider.movieDetail(movie.streamID)
            return TitleDetail(plot: d.plot, genre: d.genre, cast: d.cast, duration: d.duration, year: d.released.map { String($0.prefix(4)) },
                               backdrop: d.backdrop, director: d.director, age: d.age, badges: d.badges)
        case .series(let show):
            let d = try await provider.seriesDetail(show.id)
            return TitleDetail(plot: d.plot ?? show.plot, genre: d.genre, cast: d.cast, year: d.released.map { String($0.prefix(4)) },
                               backdrop: d.backdrop, seasons: d.seasons, director: d.director)
        }
    }

    func search(_ words: String) async -> [Title] {
        if jelly.login != nil { return (try? await jelly.search(words, movies: true, series: true)) ?? [] }
        return Array((titles(.movies) + titles(.series)).lazy.filter { $0.name.localizedStandardContains(words) }.prefix(60))
    }

    // MARK: What the viewer keeps and where they were

    var favourites: [Playable] { jelly.login == nil ? library.favourites : library.favourites.filter(\.isLive) + jelly.own.favourites }
    var resumePoints: [ResumePoint] { jelly.login == nil ? library.resume : jelly.own.resume }

    func isFavourite(_ item: Playable) -> Bool { favourites.contains { $0.id == item.id } }

    func toggleFavourite(_ item: Playable) {
        if item.remote != nil { jelly.toggleFavourite(item) } else { library.toggleFavourite(item) }
    }

    func resumeSeconds(_ item: Playable) -> Int? {
        item.remote == nil ? library.resume.first { $0.id == item.id && $0.seconds > 0 }?.seconds : jelly.point(item)?.seconds
    }

    func progress(_ item: Playable, seconds: Int, duration: Int) {
        if item.remote != nil { jelly.progress(item, seconds: seconds, duration: duration) } else { library.progress(item, seconds: seconds, duration: duration) }
    }

    func play(_ item: Playable, in list: [Playable] = [], fromStart: Bool = false) {
        if item.isLive { library.watched(channel: item) }
        watching = PhoneWatching(item: item, list: list, fromStart: fromStart)
    }

    func address(_ item: Playable, attempt: Int) -> URL? { provider.streamURL(item, attempt: attempt, format: .automatic) }
}
