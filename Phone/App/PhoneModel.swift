import SwiftUI

/// What is on the screen in the player, and the list to step through: channels, or the episodes of a show.
struct PhoneWatching: Identifiable {
    let item: Playable
    var list: [Playable] = []
    var fromStart = false
    /// A source is still to be picked, or was just picked by hand.
    var choosing = false
    var picked = false
    var id: String { item.id + (choosing ? "|choose" : picked ? "|picked" : "") }
}

/// A guide that could belong to a channel, with what is on there now.
struct PhoneGuideOption: Identifiable {
    let choice: GuideFile.Choice
    let now: String?
    var id: String { choice.id }
}

@MainActor @Observable
final class PhoneModel {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"

    let account: Account
    let provider: TVProvider
    var groups: [Category] = [] { didSet { remake() } }
    /// Copies of a channel as one entry, as on the Apple TV.
    var channels: [Playable] = [] { didSet { remake(); guideIndex = nil } }
    private var every: [Playable] = []
    /// The copies of each folded channel, sharpest first.
    private var copies: [String: [Playable]] = [:]
    @ObservationIgnored private var foldRound = 0
    var movies: [Playable] = [] { didSet { remake() } }
    var series: [Series] = [] { didSet { remake() } }
    private var movieGroups: [Category] = [] { didSet { remake() } }
    private var seriesGroups: [Category] = [] { didSet { remake() } }
    /// Lists that are worked out once until something they are made from changes: a provider can have 100,000 films,
    /// and a page asks every time it draws.
    private var stock = 0
    @ObservationIgnored private var memo: [String: Any] = [:]
    var problem: String?
    var loaded = false
    var watching: PhoneWatching?
    /// "Who's watching?" is up.
    var choosingProfile = false
    /// Several channels side by side, starting with this one.
    var multi: PhoneWatching?
    /// Rows from Trakt, Simkl and your own links, as on the Apple TV.
    let lists = ListStore()
    let titleStore = TitleStore()
    /// A listed title that was found on the server, whose page is to open.
    var going: Going?
    /// Everyone who watches, as the Apple TV has them: they arrive with sync. Who holds the phone is the active one.
    var household: Household { didSet { Self.save(household, "household") } }
    var profile: Profile { household.active }
    let tracker = Tracker()
    private(set) var info: AccountInfo?
    /// For the player, which is the Apple TV's.
    @ObservationIgnored weak var player: PlayerModel?
    @ObservationIgnored var carried: Carried?
    @ObservationIgnored var unkept: Set<String> = []
    let recordings = Recordings()
    /// Favorites, recent channels and where films were left, kept the way the Apple TV keeps them.
    var library: Library {
        didSet {
            Self.save(library, key)
            changed()
            if library.hiddenGroups != oldValue.hiddenGroups || library.allowedGroups != oldValue.allowedGroups
                || library.hiddenChannels != oldValue.hiddenChannels || library.groupNames != oldValue.groupNames
                || library.channelNames != oldValue.channelNames || library.groupOrder != oldValue.groupOrder
                || library.channelOrder != oldValue.channelOrder { remake(); guideIndex = nil }
            if library.splits != oldValue.splits || library.picks != oldValue.picks { Task { await refold() } }
            if library.reminders != oldValue.reminders { PhoneNotices.schedule(library.reminders, early: preferences.remindLead) }
        }
    }
    var preferences: Preferences {
        didSet {
            Self.save(preferences, "preferences")
            changed()
            Agent.use(preferences.agent)
            TimeOfDay.full = preferences.fullClock
            if preferences.fold != oldValue.fold { Task { await refold() } }
            if preferences.extraGuide != oldValue.extraGuide { Task { await readExtra() } }
            if preferences.remindLead != oldValue.remindLead { PhoneNotices.schedule(library.reminders, early: preferences.remindLead) }
        }
    }
    /// The same account as on the Apple TV: see the sync part below.
    let sync = Sync()
    /// The TV provider's login, when sync brings one to a phone that isn't signed in yet.
    @ObservationIgnored var brought: (Account) -> Void = { _ in }
    @ObservationIgnored private var taking = false
    let sports = SportsModel()
    /// The viewer's own Jellyfin server, whose movies and shows then stand in place of the provider's.
    let jelly = JellyfinHome()
    private var shelf: JellyfinHome.Shelf? { didSet { remake() } }
    var jellyProblem: String?
    /// The provider's films and shows: whether they were asked for, and what went wrong.
    var titlesReady = false
    var titlesProblem: String?
    /// Moving pictures: picked on this device, or the small copy that came with sync.
    private var faces: [String: LocalFace] = PhoneModel.read("faces") ?? [:] { didSet { Self.save(faces, "faces") } }
    private var file: GuideFile?
    @ObservationIgnored private var guideIndex: GuideSearch?
    @ObservationIgnored private var guideTask: Task<Void, Never>?
    @ObservationIgnored private var guideAt = Date.distantPast
    private var guideRead = false
    /// When the channels were last fetched, and when Thor last came on screen.
    @ObservationIgnored private var listAt: Date?
    @ObservationIgnored private var openedAt = Date()
    @ObservationIgnored var left = false
    /// The guide from your own link, for channels the provider has none for.
    private var extraFile: GuideFile?
    /// Movies and TV shows can be put away on this device.
    var showMovies = UserDefaults.standard.object(forKey: "phoneMovies") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showMovies, forKey: "phoneMovies"); remake() }
    }
    /// Home rows that are switched off on this device, beside the three that sync with the Apple TV.
    private var rowsOff = Set(UserDefaults.standard.stringArray(forKey: "phoneRowsOff") ?? []) {
        didSet { UserDefaults.standard.set(Array(rowsOff), forKey: "phoneRowsOff") }
    }
    var hiddenRows: Set<String> {
        var off = rowsOff
        if !preferences.homeGames { off.insert(HomePart.games.rawValue) }
        if !preferences.homeFavorites { off.insert(HomePart.favorites.rawValue) }
        if !preferences.homeRecent { off.insert(HomePart.recent.rawValue) }
        return off
    }

    func show(row: HomePart, _ on: Bool) {
        switch row {
        case .games: preferences.homeGames = on
        case .favorites: preferences.homeFavorites = on
        case .recent: preferences.homeRecent = on
        default: if on { rowsOff.remove(row.rawValue) } else { rowsOff.insert(row.rawValue) }
        }
    }

    var showSeries = UserDefaults.standard.object(forKey: "phoneShows") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showSeries, forKey: "phoneShows"); remake() }
    }
    private var short: [String: [Programme]] = [:]
    @ObservationIgnored private var finder: GameFinder?
    /// The same without the guide, for while that is still on its way.
    @ObservationIgnored private var namesOnly: GameFinder?
    private var key: String { Self.libraryKey(account, household.activeID) }

    private static func libraryKey(_ account: Account, _ profile: String) -> String {
        "library|\(account.id)" + (profile == Household.first ? "" : "|\(profile)")
    }

    init(account: Account) {
        self.account = account
        provider = account.provider
        var household: Household = Self.read("household") ?? Household()
        household.dropUnusedMain(blank: { (Self.read(Self.libraryKey(account, Household.first)) ?? Library()).isBlank })
        self.household = household
        library = Self.read(Self.libraryKey(account, household.activeID)) ?? Library()
        preferences = Self.read("preferences") ?? Preferences()
        Agent.use(preferences.agent)
        TimeOfDay.full = preferences.fullClock
        choosingProfile = household.profiles.count > 1 || preferences.askProfile
        limit()
        sports.use(profile: household.activeID, samples: account.server == Account.demo)
        jelly.changed = { [weak self] in Task { await self?.loadJelly() } }
        jelly.wantsPrevious = { [weak self] in self?.preferences.previousSource == true }
        jelly.wantsSharpness = { [weak self] in self?.preferences.firstSharpness ?? "" }
        jelly.attach(household.active.kids ? nil : jelly.links[household.activeID])
    }

    /// A kids profile never opens without its limits, even with a playlist it hasn't seen before. As on the Apple TV.
    private func limit() {
        if profile.kids, library.allowedGroups == nil { library.allowOnly(live: []) }
    }

    /// The channel groups a profile is limited to.
    func allowed(_ id: String?) -> Set<String> {
        guard let id else { return [] }
        let own = id == household.activeID ? library : Self.read(Self.libraryKey(account, id)) ?? Library()
        return Set((own.allowedGroups ?? []).compactMap { $0.hasPrefix("live|") ? String($0.dropFirst(5)) : nil })
    }

    func save(_ draft: ProfileDraft) {
        var saved = draft.id
        if let id = draft.id {
            household.edit(id) { $0.name = draft.name; $0.color = draft.color; $0.kids = draft.kids }
        } else {
            saved = household.add(name: draft.name, color: draft.color, kids: draft.kids)?.id
        }
        household.dropUnusedMain(blank: { (Self.read(Self.libraryKey(account, Household.first)) ?? Library()).isBlank })
        guard let saved, let one = household.profiles.first(where: { $0.id == saved }) else { return }
        let groups = one.kids ? Array(draft.groups) : nil
        if saved == household.activeID {
            library.allowOnly(live: groups)
            jelly.attach(profile.kids ? nil : jelly.links[saved])
            Task { await loadJelly() }
        } else {
            var own: Library = Self.read(Self.libraryKey(account, saved)) ?? Library()
            own.allowOnly(live: groups)
            Self.save(own, Self.libraryKey(account, saved))
        }
        Sync.touched = Date()
    }

    func removeProfile(_ id: String) {
        let was = household.activeID
        guard household.remove(id) else { return }
        lists.forget(id)
        jelly.keep(nil, for: id)
        Sync.touched = Date()
        if was != household.activeID { reload() }
    }

    /// The whole guide, for finding a program by its name.
    func search(guide words: String) async -> GuideSearch.Result {
        await readGuide()
        guard let file else { return GuideSearch.Result() }
        if guideIndex == nil {
            let all = allShown
            guideIndex = await Task.detached { GuideSearch(channels: all, guides: [file]) }.value
        }
        let liked = Set(library.favourites.map(\.id)), index = guideIndex
        return await Task.detached { index?.find(words, favourites: liked) ?? GuideSearch.Result() }.value
    }

    /// Another profile takes the phone: its own favorites, places, teams and server.
    func choose(_ next: Profile) {
        household.activate(next.id)
        reload()
    }

    private func reload() {
        taking = true
        library = Self.read(key) ?? Library()
        limit()
        taking = false
        sports.use(profile: household.activeID, samples: account.server == Account.demo)
        jelly.attach(profile.kids ? nil : jelly.links[household.activeID])
        Task { await loadJelly() }
    }

    private static func read<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func save<T: Encodable>(_ value: T, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    func carry(to next: Account) {
        guard next.id != account.id else { return }
        for one in household.profiles.map(\.id) {
            guard let data = UserDefaults.standard.data(forKey: Self.libraryKey(account, one)),
                  UserDefaults.standard.data(forKey: Self.libraryKey(next, one)) == nil else { continue }
            UserDefaults.standard.set(data, forKey: Self.libraryKey(next, one))
        }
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
            // For the clock the provider's archive goes by.
            info = try? await provider.login()
            groups = try await provider.categories(.live)
            every = try await provider.channels(category: nil)
            await refold()
            loaded = true
            listAt = Date()
        } catch {
            // What is on the screen already stays there.
            testLog("Lists didn't load: \(error.localizedDescription)")
            if !loaded { problem = error.localizedDescription }
            return
        }
        // A list's guide is one file, which the channel rows wait for: fetched beside the films, not after them.
        if account.isList || !library.guides.isEmpty { Task { await readGuide() } }
        Task { await readExtra() }
        await loadTitles()
    }

    func reloadTitles() async {
        titlesReady = false
        jelly.forgetLists()
        await loadTitles()
    }

    private func loadTitles() async {
        defer { titlesReady = true }
        await loadJelly()
        // Not every provider has films or shows.
        titlesProblem = nil
        movieGroups = (try? await provider.categories(.movies)) ?? []
        movies = await everything(movieGroups) { try await provider.movies(category: $0) }
        seriesGroups = (try? await provider.categories(.series)) ?? []
        series = await everything(seriesGroups) { try await provider.series(category: $0) }
    }

    /// All at once, and category by category where a provider's list is too much for one answer.
    private func everything<T>(_ groups: [Category], _ ask: (String?) async throws -> [T]) async -> [T] {
        do { return try await ask(nil) } catch {
            var found: [T] = []
            for group in groups.prefix(30) { found += (try? await ask(group.id)) ?? [] }
            if found.isEmpty, !groups.isEmpty { titlesProblem = error.localizedDescription }
            return found
        }
    }

    // MARK: Profile picture

    private struct LocalFace: Codable {
        let still: Data
        let step: Double
        let stamp: Int
    }

    func face(_ one: Profile) -> Profile {
        guard let own = faces[one.id] else { return one }
        var shown = one
        shown.photo = own.still
        shown.step = own.step
        shown.stamp = own.stamp
        return shown
    }

    /// The Apple TV's moving pictures. One picked on this device stays.
    private func takeFaces(_ synced: Json?) {
        for one in household.profiles {
            // Stamps of picked ones are below this, those that came with sync above it.
            if let own = faces[one.id], own.stamp < -(1 << 24) { continue }
            guard let photo = one.photo, let face = synced?[one.id], face["still"] == .text(SyncState.stillMark(photo)),
                  let strip: Data = face["strip"]?.read(), let step: Double = face["step"]?.read() else {
                faces[one.id] = nil
                continue
            }
            let stamp = -Int((UInt64(Backup.fingerprint(strip.base64EncodedString()), radix: 16) ?? 1) & 0xFF_FFFF) - 1
            guard faces[one.id]?.stamp != stamp else { continue }
            var next = one
            next.stamp = stamp
            ProfilePhoto.keep(strip, for: next, replacing: self.face(one))
            faces[one.id] = LocalFace(still: photo, step: step, stamp: stamp)
        }
    }

    /// False if the picture doesn't move.
    func take(picture: Data) async -> Bool {
        let one = profile
        guard let ready = await Task.detached(operation: { ProfilePhoto.convert(picture) }).value,
              let strip = ready.strip, let step = ready.step else { return false }
        let new = LocalFace(still: ready.still, step: step, stamp: -Int(Date().timeIntervalSince1970))
        var next = one
        next.stamp = new.stamp
        ProfilePhoto.keep(strip, for: next, replacing: face(one))
        faces[one.id] = new
        return true
    }

    func loadJelly() async {
        guard jelly.login != nil else { shelf = nil; jellyProblem = nil; return }
        do {
            shelf = try await jelly.lists()
            jellyProblem = nil
        } catch is CancellationError {
        } catch {
            jellyProblem = error.localizedDescription
            testLog("Jellyfin: \(error.localizedDescription)")
        }
    }

    // MARK: Channels

    /// Back on screen: what has grown old by the settings is fetched again.
    func cameBack() {
        guard left else { return }
        left = false
        openedAt = Date()
        guard loaded else { return }
        if preferences.listRefresh.isDue(listAt, opened: openedAt) { Task { await load() } } else if file != nil { Task { await readGuide() } }
    }

    /// The channel a reminder was for.
    func open(channel id: String) {
        guard let channel = every.first(where: { $0.id == id }) else { return }
        choosingProfile = false
        multi = nil
        play(library.renamed([channel])[0])
    }

    func updateNow() async {
        guideAt = .distantPast
        await load()
        if file != nil { await readGuide() }
        await readExtra()
    }

    /// The categories in the viewer's order and under their names, without the hidden ones.
    var shownGroups: [Category] {
        library.arranged(.live, groups).filter { !library.isHidden(.live, group: $0.id) }.map { library.name(.live, $0) }
    }

    private func made<T>(_ key: String, _ make: () -> T) -> T {
        // Read, so that a page draws again when it changes.
        let key = "\(stock)|\(jelly.login != nil)|\(key)"
        if let kept = memo[key] as? T { return kept }
        let new = make()
        memo[key] = new
        return new
    }

    private func remake() {
        memo = [:]
        stock &+= 1
    }

    /// Every channel that isn't hidden.
    var allShown: [Playable] { made("all") { shown(channels) } }

    /// A list without what is hidden, under the viewer's own names.
    func shown(_ list: [Playable]) -> [Playable] {
        library.renamed(list.filter { !library.isHidden(channel: $0) && !library.isHidden(.live, group: $0.group) })
    }

    func channels(in group: String?) -> [Playable] {
        guard let group else { return library.renamed(library.favourites.filter(\.isLive)) }
        return made("in|" + group) {
            shown(library.arranged(channels: channels.filter { $0.group == group || $0.also?.contains(group) == true }, in: group))
        }
    }

    /// What is on and what comes after: from the guide you picked by hand, the provider's, or your own link's.
    func guide(_ channel: Playable, count: Int = 2) -> [Programme] {
        let all: [Programme]
        if let chosen = library.guides[channel.id] {
            all = [file, extraFile].compactMap { $0?.channels[chosen] }.first ?? []
        } else {
            let own = account.isList ? file?.programmes(id: channel.guideID, name: channel.title) ?? [] : short[channel.id] ?? []
            all = own.isEmpty ? extraFile?.programmes(id: channel.guideID, name: channel.title) ?? [] : own
        }
        let shift = preferences.guideShift
        return Array(all.lazy.map { $0.shifted(hours: shift) }.filter { $0.end > Date() }.prefix(count))
    }

    /// An Xtream server is asked channel by channel, as each comes into view.
    func askGuide(_ channel: Playable) async {
        guard channel.isLive, !account.isList, short[channel.id]?.contains(where: { $0.end > Date() }) != true else { return }
        // Kept even when nothing came, so that the guide can tell "none" from "not yet".
        short[channel.id] = (try? await provider.guide(channel: channel.streamID, limit: 12)) ?? []
    }

    /// False while a channel's guide is still on its way.
    func guideAnswered(_ channel: Playable) -> Bool { account.isList ? guideRead : short[channel.id] != nil }

    /// The whole guide, fetched once however many ask, and again when the hours it holds run short.
    private func readGuide() async {
        if let guideTask { return await guideTask.value }
        // What is read holds 12 hours, so it is read again before those run out whatever is set.
        guard file == nil || preferences.guideRefresh.isDue(guideAt, opened: openedAt) || -guideAt.timeIntervalSinceNow > 11 * 3600 else { return }
        let task = Task {
            defer { guideRead = true; guideTask = nil }
            guard let url = await provider.guideFiles().first, let new = await Self.guideFile(url, "guide.xml") else { return }
            file = new
            guideAt = Date()
            guideIndex = nil
            finder = nil
        }
        guideTask = task
        await task.value
    }

    private static func guideFile(_ url: URL, _ name: String) async -> GuideFile? {
        await Task.detached { () -> GuideFile? in
            let new = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            guard (try? await XtreamClient.download(url, to: new, .shared)) != nil,
                  var data = try? Data(contentsOf: new, options: .mappedIfSafe) else { return nil }
            if let body = GuideFile.gzipBody(data), let open = try? (body as NSData).decompressed(using: .zlib) { data = open as Data }
            return GuideFile(data: data, window: Date().addingTimeInterval(-3600)...Date().addingTimeInterval(43200))
        }.value
    }

    private func readExtra() async {
        let link = preferences.extraGuide
        guard let url = URL(string: link), url.scheme != nil else { extraFile = nil; return }
        let new = await Self.guideFile(url, "extra.xml")
        if link == preferences.extraGuide { extraFile = new }
    }

    /// Guides that could belong to a channel, the likeliest first, each with what is on there now.
    func guideOptions(for channel: Playable, query: String) async -> [PhoneGuideOption] {
        await readGuide()
        let files = [file, extraFile].compactMap { $0 }, shift = preferences.guideShift
        return await Task.detached(priority: .userInitiated) { () -> [PhoneGuideOption] in
            guard let all = GuideFile.joined(files) else { return [] }
            let clock = Date().addingTimeInterval(TimeInterval(-shift * 3600))
            return all.choices(like: channel.title, query: query).map { choice in
                PhoneGuideOption(choice: choice, now: all.channels[choice.id]?.first { $0.isOn(at: clock) }?.title)
            }
        }.value
    }

    // MARK: Copies of a channel

    /// "ABC", "ABC HD" and "ABC FHD" as one entry, unless that is switched off.
    private func refold() async {
        let all = every
        foldRound += 1
        let round = foldRound
        finder = nil
        namesOnly = nil
        guard preferences.fold else { channels = all; copies = [:]; return }
        let picks = library.picks.filter { !library.isHidden(channel: $0) }, splits = library.splits
        let entries = await Task.detached(priority: .userInitiated) { ChannelFold.fold(all, picks: picks, splits: splits) }.value
        guard round == foldRound else { return }
        var found: [String: [Playable]] = [:]
        for entry in entries where entry.versions.count > 1 { for one in entry.versions { found[one.id] = entry.versions } }
        copies = found
        channels = entries.map(\.shown)
    }

    /// All copies of a channel, sharpest first. Just the channel itself when there are none.
    func versions(of channel: Playable) -> [Playable] {
        guard preferences.fold, channel.isLive, !library.splits.contains(channel.id) else { return [channel] }
        return library.renamed(copies[channel.id] ?? [channel])
    }

    /// Plays this copy from now on. The sharpest needs no picking.
    func pick(_ version: Playable, of channel: Playable) {
        let all = versions(of: channel)
        library.pick(version.id == all.first?.id ? nil : version, among: all + [channel])
    }

    func split(_ channel: Playable) { library.split(versions(of: channel)) }

    func unsplit(_ channel: Playable) { library.unsplit(every.filter { ChannelFold.Mark($0)?.name == ChannelFold.Mark(channel)?.name }) }

    /// The user's channels that carry a game, best first.
    func channels(for game: Game, quick: Bool = false) async -> [ChannelMatch] {
        if quick, finder == nil {
            if namesOnly == nil {
                let all = every
                guard !all.isEmpty else { return [] }
                namesOnly = await Task.detached { GameFinder(channels: all, guide: nil) }.value
            }
        } else if finder == nil {
            await readGuide()
            let all = every, guide = file
            guard !all.isEmpty else { return [] }
            finder = await Task.detached { GameFinder(channels: all, guide: guide) }.value
        }
        guard let finder = finder ?? (quick ? namesOnly : nil) else { return [] }
        let liked = Set(library.favourites.map(\.id))
        let found = await Task.detached { finder.channels(for: game, favourites: liked) }.value
        // Not what this profile doesn't get to see.
        return found.filter { !library.isHidden(channel: $0.channel) && !library.isHidden(.live, group: $0.channel.group) }
    }

    // MARK: Movies and shows

    /// Whether their page is in the menu. Not only once they are in: a slow list would leave no way to it, or to why.
    var offersTitles: Bool { !profile.kids && (showMovies || showSeries) }

    /// A kids profile has live channels only, as on the Apple TV.
    var hasTitles: Bool { !profile.kids && (showMovies || showSeries) && (jelly.login != nil || !movies.isEmpty || !series.isEmpty) }

    func titles(_ section: Catalogue) -> [Title] {
        guard !profile.kids, section == .movies ? showMovies : showSeries else { return [] }
        return made("titles|\(section.rawValue)") { everyTitle(section) }
    }

    /// The provider's categories, for ordering and hiding them.
    func categories(_ section: Catalogue) -> [Category] { section == .live ? groups : section == .movies ? movieGroups : seriesGroups }

    private func everyTitle(_ section: Catalogue) -> [Title] {
        if jelly.login != nil { return shelf?.titles[section] ?? [] }
        let all = section == .movies ? movies.map(Title.movie) : series.map(Title.series)
        return library.hidesGroups ? all.filter { !library.isHidden(section, group: $0.group) } : all
    }

    /// The categories with what is in them, in the provider's or the server's order.
    func shelves(_ section: Catalogue) -> [(group: Category, titles: [Title])] { made("shelves|\(section.rawValue)") { sorted(section) } }

    private func sorted(_ section: Catalogue) -> [(group: Category, titles: [Title])] {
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
        let arranged = jelly.login == nil ? library.arranged(section, order).filter { !library.isHidden(section, group: $0.id) }.map { library.name(section, $0) } : order
        return arranged.compactMap { group -> (group: Category, titles: [Title])? in
            guard let list = byGroup[group.id], !list.isEmpty else { return nil }
            return (group: group, titles: list)
        }
    }

    /// Home's big picture, picked as on the Apple TV: your lists and your first few categories, one from each in turn.
    /// The newest of everything would be mostly the provider's copies in other languages.
    var featured: [Title] { featured(in: nil) }

    /// The same, of films only, or of shows only, for the big picture on Movies & TV.
    func featured(in section: Catalogue?) -> [Title] {
        guard !profile.kids else { return [] }
        let own = (section.map { [$0] } ?? [Catalogue.movies, .series]).flatMap { shelves($0).prefix(jelly.login == nil ? 3 : 40) }
        let wanted: (Title) -> Bool = { one in
            switch (section, one) {
            case (nil, _), (.movies?, .movie), (.series?, .series): return true
            default: return false
            }
        }
        let all = lists.rows.map { (name: $0.name, titles: $0.titles.filter(wanted)) } + own.map { (name: $0.group.name, titles: $0.titles) }
        let rows = all.filter { !Anime.names($0.name) }.map(\.titles)
        let anime = Set(all.filter { Anime.names($0.name) }.flatMap { $0.titles.map(\.id) }).union(lists.anime).union(jelly.anime)
        var out: [Title] = [], seen = Set<String>()
        for place in 0..<(rows.map(\.count).max() ?? 0) {
            for row in rows where row.indices.contains(place) && out.count < 8 {
                let one = row[place]
                // With Jellyfin signed in, nothing of the provider's, whatever a list still holds from before.
                if jelly.login != nil, one.playable.remote == nil { continue }
                if one.art != nil, !anime.contains(one.id), seen.insert(one.name.lowercased()).inserted { out.append(one) }
            }
            if out.count >= 8 { break }
        }
        return out
    }

    func glance(_ title: Title) -> TitleGlance? { jelly.login == nil ? nil : jelly.glance(title) }

    func detail(_ title: Title) async throws -> TitleDetail {
        if title.playable.remote != nil { return try await jelly.detail(title).detail }
        switch title {
        case .movie(let movie):
            let d = try await provider.movieDetail(movie.streamID)
            return TitleDetail(plot: d.plot, genre: d.genre, cast: d.cast, duration: d.duration, year: d.released.map { String($0.prefix(4)) },
                               backdrop: d.backdrop, tmdb: d.tmdb, director: d.director, age: d.age, badges: d.badges)
        case .series(let show):
            let d = try await provider.seriesDetail(show.id)
            return TitleDetail(plot: d.plot ?? show.plot, genre: d.genre, cast: d.cast, year: d.released.map { String($0.prefix(4)) },
                               backdrop: d.backdrop, tmdb: d.tmdb, seasons: d.seasons, director: d.director)
        }
    }

    func search(_ words: String) async -> [Title] { (try? await found(words)) ?? [] }

    /// The same, saying why when the server doesn't answer.
    func found(_ words: String) async throws -> [Title] {
        if profile.kids { return [] }
        if jelly.login != nil { return try await jelly.search(words, movies: true, series: true) }
        let all = titles(.movies) + titles(.series)
        return await Task.detached { Array(all.lazy.filter { $0.name.localizedStandardContains(words) }.prefix(60)) }.value
    }

    // MARK: What the viewer keeps and where they were

    var favourites: [Playable] { jelly.login == nil ? library.favourites : library.favourites.filter(\.isLive) + jelly.own.favourites }
    var resumePoints: [ResumePoint] { jelly.login == nil ? library.resume : jelly.own.resume }

    /// A channel is a favorite when any copy of it is.
    func isFavourite(_ item: Playable) -> Bool {
        let ids = Set(versions(of: item).map(\.id))
        return favourites.contains { ids.contains($0.id) }
    }

    func toggleFavourite(_ item: Playable) {
        if item.remote != nil { jelly.toggleFavourite(item); return }
        let saved = versions(of: item).filter(library.isFavourite)
        if saved.isEmpty { library.toggleFavourite(item) } else { saved.forEach { library.toggleFavourite($0) } }
    }

    func resumeSeconds(_ item: Playable) -> Int? {
        item.remote == nil ? library.resume.first { $0.id == item.id && $0.seconds > 0 }?.seconds : jelly.point(item)?.seconds
    }

    func progress(_ item: Playable, seconds: Int, duration: Int) {
        if item.remote != nil { jelly.progress(item, seconds: seconds, duration: duration) } else { library.progress(item, seconds: seconds, duration: duration) }
    }

    func play(_ item: Playable, in list: [Playable] = [], fromStart: Bool = false) {
        if item.isLive { library.watched(channel: item) }
        watching = PhoneWatching(item: item, list: list, fromStart: fromStart, choosing: asksSource(item))
    }

    func address(_ item: Playable, attempt: Int, from: Int = 0) -> URL? {
        if let past = item.past { return archiveURL(item, past, from: from, attempt: attempt) }
        var item = item
        // A favorite that came from another device has no address of its own: a list's channel is found again by its number.
        if account.isList, item.link == nil, let own = (every + movies).first(where: { $0.id == item.id }) { item = own }
        return provider.streamURL(item, attempt: attempt, format: preferences.format)
    }

    private func archiveURL(_ item: Playable, _ past: Past, from: Int, attempt: Int) -> URL? {
        let shift = Double(preferences.archiveShift) * 3600
        let start = past.start.addingTimeInterval(shift + Double(from / 60 * 60)), end = past.end.addingTimeInterval(shift)
        if account.isList { return CatchUp.link(item, from: start, until: min(end, Date())) }
        // Most panels send it as one piece, some only as a list of parts.
        return CatchUp.xtream(account, id: item.streamID, from: start, minutes: Int((min(end, Date()).timeIntervalSince(start) / 60).rounded(.up)),
                              zone: info?.zone ?? .current, ending: attempt % 2 == 1 ? "m3u8" : "ts")
    }

    /// What was on a channel and can still be had, the latest first.
    func pastShows(_ channel: Playable) async -> [Programme] {
        guard preferences.catchUp, channel.archive != nil else { return [] }
        var known = (try? await provider.past(channel)) ?? []
        if known.isEmpty { known = file?.programmes(id: channel.guideID, name: channel.title) ?? [] }
        let now = Date()
        known = known.map { $0.shifted(hours: preferences.guideShift) }
        return known.filter { $0.end <= now && CatchUp.reaches(channel, $0.start, now: now) }.sorted { $0.start > $1.start }
    }

    /// Trakt and Simkl ask what is playing. A film is looked up, unless its number came with it.
    func watched(as item: Playable) async -> Watched? {
        guard item.kind == .movie, item.tmdb == nil else { return Watched(item) }
        let more = try? await detail(.movie(item))
        return Watched(item, tmdb: more?.tmdb, year: more?.year.flatMap { Int($0) })
    }

    // MARK: Sync

    // What the shared Sync asks of the app, as AppModel does on the Apple TV. The phone never writes the logins:
    // what the box holds of them stays as it is.

    var opening: Bool { false }
    func rearrange() {}

    private func changed() { if !taking { Sync.touched = Date() } }

    /// The demo playlist's things are never synced, and neither is a phone that isn't signed in yet.
    private var synced: Account? { account.server == Account.demo ? nil : account }

    private func shelfKey(_ state: Json?, _ account: Account, _ profile: String) -> String {
        let usual = SyncState.key(Backup.fingerprint(account.id), profile)
        let shelves = state?["shelves"]
        guard shelves?[usual] == nil, !account.isList else { return usual }
        let user = Json.text(Backup.fingerprint(account.username))
        return shelves?.keys.first { $0.hasSuffix("|" + profile) && shelves?[$0]?["user"] == user } ?? usual
    }

    private func saved(_ account: Account, _ profile: String) -> Library? {
        profile == household.activeID ? library : Self.read(Self.libraryKey(account, profile))
    }

    func syncState(over old: Json?, logins: Bool) -> (state: Json, own: Set<String>) {
        var state = old ?? .object([:]), own = Set<String>()
        state["style"] = SyncState.style(preferences)
        var sports = state["sports"] ?? .object([:]), shelves = state["shelves"] ?? .object([:])
        for id in household.profiles.map(\.id) {
            let choices: SportsChoices? = Self.read(SportsModel.key(id))
            if let choices { sports[id] = SyncState.sports(choices) }
            if let account = synced, let library = saved(account, id), var shelf = SyncState.shelf(library) {
                let key = shelfKey(old, account, id)
                shelf["user"] = .text(Backup.fingerprint(account.isList ? account.id : account.username))
                shelves[key] = shelf
                own.insert(key)
            }
        }
        state["sports"] = sports
        state["shelves"] = shelves
        // Profiles added or changed here go along, once the box has the TV's to join them with.
        if old?["people"] != nil { state["people"] = SyncState.people(household) }
        // The logins stay as the Apple TVs left them, so that a differently typed address can't turn up on the TV as a second playlist.
        return (state, own)
    }

    func take(_ state: Json, logins: Bool) {
        taking = true
        defer { taking = false }
        let watching = household.activeID
        if let people: [Profile] = state["people"]?.read() {
            var home = household
            home.take(people)
            if home != household { household = home }
            takeFaces(state["faces"])
        }
        if let style = state["style"] {
            let next = SyncState.apply(style, to: preferences)
            if next != preferences { preferences = next }
        }
        for id in household.profiles.map(\.id) {
            if let account = synced, var next: Library = state["shelves"]?[shelfKey(state, account, id)]?.read() {
                let was = saved(account, id) ?? Library()
                next.keepOwn(from: was)
                if next != was {
                    if id == household.activeID { library = next } else { Self.save(next, Self.libraryKey(account, id)) }
                }
            }
            if let choices: SportsChoices = state["sports"]?[id]?.read() { Self.save(choices, SportsModel.key(id)) }
        }
        limit()
        sports.use(profile: household.activeID, samples: account.server == Account.demo)
        // The profile that was watching can be gone.
        if watching != household.activeID { Task { reload() } }
        // After the code has been saved, which follows right after this.
        if synced == nil, let sent: [Account] = state["logins"]?.read(), let first = sent.first { Task { brought(first) } }
    }
}
